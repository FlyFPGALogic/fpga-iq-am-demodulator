// Two simultaneous 2 MS/s code streams, one enable every 25 system clocks.
// The reference crossing supplies only the period. The lag is measured by
// comparing both fundamental phasors over the same two-period DFT window.
module lag_meter(
    input wire clk,rst,en,
    input wire [7:0] ref_code,out_code,
    output reg valid,negative,
    output reg [14:0] deg100,us10
);
    // Code 128 is the centre of both overlay inputs. Require a bipolar
    // excursion on each before accepting another rising crossing.
    reg arm_r,arm_o,seen_r,seen_o;
    reg [21:0] age_r,age_o,out_period;
    wire rise_r=arm_r && ref_code>=132;
    wire rise_o=arm_o && out_code>=132;
    wire [21:0] period=age_r+22'd1;
    wire period_ok=seen_r && period>=2400 && period<=2200000;
    // Scale the missing-edge timeout to the last complete period.
    reg [21:0] timeout;
    wire lost=age_r>=timeout || age_o>=timeout;
    always @(posedge clk) begin
        if(rst) begin
            arm_r<=0; arm_o<=0; seen_r<=0; seen_o<=0;
            age_r<=0; age_o<=0; out_period<=0; timeout<=2300000;
        end else if(en) begin
            if(ref_code<=124) arm_r<=1;
            if(out_code<=124) arm_o<=1;
            if(rise_r) begin
                seen_r<=1; age_r<=0; arm_r<=0;
                if(period_ok) timeout<=period>1500000 ? 22'd2300000 : period+(period>>1);
            end else if(age_r<2300000) age_r<=age_r+1'b1;
            if(rise_o) begin
                if(seen_o) out_period<=age_o+22'd1;
                seen_o<=1; age_o<=0; arm_o<=0;
            end else if(age_o<2300000) age_o<=age_o+1'b1;
        end
    end

    // Use the existing 100-point quadrature tables. The phase accumulator
    // advances exactly 100 addresses in N samples, with no divider.
    reg signed [15:0] c_rom[0:127],s_rom[0:127];
    initial begin
        $readmemh("rtl/cos.hex",c_rom);
        $readmemh("rtl/negsin.hex",s_rom);
    end
    reg [6:0] index;
    reg [21:0] rem,window_n;
    reg run,second,add,last,finish;
    wire [21:0] next_rem=rem+22'd100;
    wire advance=next_rem>=window_n;
    wire wrap_index=advance && index==99;
    // Abandon a long DFT immediately on a large frequency step. Small
    // changes can still complete their window while dragging the slider.
    wire [21:0] change=period>window_n ? period-window_n : window_n-period;
    wire retune=en && rise_r && window_n!=0 && change>(window_n>>4);
    wire launch=en && rise_r && period_ok && (!run || retune) && !lost;
    reg signed [15:0] cos_v,sin_v;
    wire signed [15:0] cos_round=cos_v+16'sd64;
    wire signed [15:0] sin_round=sin_v+16'sd64;
    wire signed [7:0] xr={~ref_code[7],ref_code[6:0]};
    wire signed [7:0] xo={~out_code[7],out_code[6:0]};
    reg signed [16:0] ri,rq,oi,oq;
    reg signed [38:0] ar,br,ao,bo;
    always @(posedge clk) begin
        cos_v<=c_rom[index]; sin_v<=s_rom[index];
        ri<=xr*$signed(cos_round[15:7]); rq<=xr*$signed(sin_round[15:7]);
        oi<=xo*$signed(cos_round[15:7]); oq<=xo*$signed(sin_round[15:7]);
        add<=en && run;
        last<=en && run && second && wrap_index;
        finish<=last;
        if(rst || lost) begin
            run<=0; add<=0; last<=0; finish<=0;
            index<=0; rem<=0; second<=0; window_n<=0;
        end else if(launch) begin
            run<=1; window_n<=period; index<=0; rem<=0; second<=0;
            add<=0; last<=0; finish<=0;
            ar<=0; br<=0; ao<=0; bo<=0;
        end else begin
            if(en && run) begin
                rem<=advance ? next_rem-window_n : next_rem;
                if(advance) index<=wrap_index ? 7'd0 : index+1'b1;
                if(wrap_index) begin second<=1; if(second) run<=0; end
            end
            if(add) begin
                ar<=ar+ri; br<=br+rq; ao<=ao+oi; bo<=bo+oq;
            end
        end
    end

    // Vectoring CORDIC. One turn = 2^22, atan(2^-i) rounded to turns.
    // Only one vector engine is required: snapshot the second vector so
    // that starting the next acquisition cannot disturb this calculation.
    function [21:0] atan_step;
        input [4:0] i;
        begin
            case(i)
                 0: atan_step=524288;  1: atan_step=309505;
                 2: atan_step=163534;  3: atan_step=83012;
                 4: atan_step=41667;   5: atan_step=20854;
                 6: atan_step=10430;   7: atan_step=5215;
                 8: atan_step=2608;    9: atan_step=1304;
                10: atan_step=652;    11: atan_step=326;
                12: atan_step=163;    13: atan_step=81;
                14: atan_step=41;     15: atan_step=20;
                16: atan_step=10;     17: atan_step=5;
                18: atan_step=3; default: atan_step=1;
            endcase
        end
    endfunction
    localparam IDLE=0, SHIFT=1, ROTATE=2, ANGLE=3, MAG=4, SCALE=5, REPORT=6;
    reg [2:0] state;
    reg [4:0] iter;
    reg other,strong_ref,period_match;
    reg signed [38:0] vx,vy,sx,sy,xout,yout;
    reg [21:0] z,ref_angle,delta,step_angle;
    reg [21:0] n;
    reg [17:0] mag;
    reg [23:0] factor;
    reg [33:0] d_product;
    reg [45:0] t_product;
    reg [21:0] time_mag;
    wire [21:0] abs_delta=delta[21] ? (~delta+22'd1) : delta;
    wire [21:0] rounded=abs_delta+22'd8;
    wire [21:0] gap=out_period>window_n ? out_period-window_n : window_n-out_period;
    // CORDIC magnitude is about 1.647 * 128 * N * peak amplitude.
    wire strong_vector=vx>($signed({17'd0,n})<<<9);
    always @(posedge clk) begin
        if(rst || lost || retune || (en && rise_r && !period_ok)) begin
            state<=IDLE; valid<=0; negative<=0; deg100<=0; us10<=0;
        end else case(state)
            IDLE: if(finish) begin
                n<=window_n; period_match<=gap<=(window_n>>4);
                vx<=ar[38] ? -ar : ar; vy<=ar[38] ? -br : br;
                z<=ar[38] ? 22'h200000 : 0;
                xout<=ao; yout<=bo; other<=0; iter<=0; state<=SHIFT;
            end
            SHIFT: begin
                sx<=vx>>>iter; sy<=vy>>>iter; step_angle<=atan_step(iter);
                state<=ROTATE;
            end
            ROTATE: begin
                vx<=vy[38] ? vx-sy : vx+sy;
                vy<=vy[38] ? vy+sx : vy-sx;
                z<=vy[38] ? z-step_angle : z+step_angle;
                iter<=iter+1'b1; state<=iter==19 ? ANGLE : SHIFT;
            end
            ANGLE: if(!other) begin
                ref_angle<=z; strong_ref<=strong_vector; other<=1;
                vx<=xout[38] ? -xout : xout; vy<=xout[38] ? -yout : yout;
                z<=xout[38] ? 22'h200000 : 0; iter<=0; state<=SHIFT;
            end else begin
                // Modulo subtraction wraps to [-180,180). The table is
                // -sin, so a delayed DEMOD has a positive difference.
                delta<=ref_angle-z;
                state<=MAG;
            end
            MAG: begin
                mag<=rounded[21:4]; factor<={2'd0,n}*24'd5; time_mag<=abs_delta; state<=SCALE;
            end
            SCALE: begin
                d_product<=mag*16'd36000+34'd131072;
                t_product<=time_mag*factor+46'd2097152;
                state<=REPORT;
            end
            REPORT: begin
                valid<=strong_ref && strong_vector && period_match && !(|t_product[45:37]);
                negative<=delta[21]; deg100<=d_product[32:18]; us10<=t_product[36:22];
                state<=IDLE;
            end
            default: state<=IDLE;
        endcase
    end
endmodule
