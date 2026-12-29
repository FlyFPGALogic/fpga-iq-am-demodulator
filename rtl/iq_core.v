// Fixed rates: 50 MHz system clock, 2 MS/s input, 50 kS/s output.
// Each output unit is 1/256 of an ADC code. No derived internal clocks.
module iq_core #(parameter SHORT_FIR=0, parameter integer HISTORY_DELAY=0)(
    input wire clk, rst, sample,
    input wire [7:0] adc,
    output wire signed [16:0] i_bb, q_bb,
    output wire bb_valid,
    output wire [16:0] envelope,
    output wire env_valid
);
    // Exactly 3 cycles per 100 samples. LO amplitude = 2^14.
    reg [6:0] phase;
    reg signed [15:0] cos_lut [0:127], negsin_lut [0:127];
    initial begin
        $readmemh("rtl/cos.hex",cos_lut);
        $readmemh("rtl/negsin.hex",negsin_lut);
    end
    wire signed [7:0] x = {~adc[7],adc[6:0]};
    reg signed [23:0] mix_i, mix_q;
    reg mix_valid;
    always @(posedge clk) begin
        if (rst) begin
            phase <= 0;
            mix_valid <= 0;
        end else begin
            mix_valid <= sample;
            if (sample) begin
                mix_i <= x * cos_lut[phase];
                mix_q <= x * negsin_lut[phase];
                phase <= (phase >= 97) ? phase - 7'd97 : phase + 7'd3;
            end
        end
    end
    wire signed [17:0] ci,cq;
    wire ce,ce_q;
    cic40 c1(clk,rst,mix_valid,mix_i,ci,ce);
    cic40 c2(clk,rst,mix_valid,mix_q,cq,ce_q);
    iq_fir #(.SHORT_FIR(SHORT_FIR), .HISTORY_DELAY(HISTORY_DELAY))
        lp(clk,rst,ce && ce_q,ci,cq,i_bb,q_bb,bb_valid);
    magnitude mag(clk,rst,bb_valid,i_bb,q_bb,envelope,env_valid);
endmodule

// CIC3. All integrators and combs wrap modulo 2^40, without saturation.
// The integrators are pipelined (two sample delays). Comb stages use
// consecutive sys_clk cycles, once per block of 40 input samples.
module cic40(
    input wire clk, rst, en,
    input wire signed [23:0] din,
    output reg signed [17:0] dout,
    output reg valid
);
    reg [5:0] cnt;
    reg [2:0] step;
    reg signed [39:0] a,b,c,z1,z2,z3,d1,d2;
    wire signed [39:0] result = d2 - z3 + 40'sd1048576;
    always @(posedge clk) begin
        if (rst) begin
            cnt<=0; step<=0; valid<=0; dout<=0;
            a<=0; b<=0; c<=0; z1<=0; z2<=0; z3<=0; d1<=0; d2<=0;
        end else begin
            step <= {step[1:0],en && cnt==39};
            valid <= step[2];
            if (en) begin
                a <= a + {{16{din[23]}},din};
                b <= b + a;
                c <= c + b;
                cnt <= (cnt==39) ? 6'd0 : cnt+6'd1;
            end
            if (step[0]) begin d1<=c-z1; z1<=c; end
            if (step[1]) begin d2<=d1-z2; z2<=d1; end
            // Unit carrier peak -> 8192 * 40^3 / 2^21 = 250.
            if (step[2]) begin dout<=result[38:21]; z3<=d2; end
        end
    end
endmodule

// 161 or 5 taps, 2 parallel signed MACs. The circular buffer is not reset.
// Unfilled taps are gated off after every reset, even with stale RAM.
module iq_fir #(parameter SHORT_FIR=0, parameter integer HISTORY_DELAY=0)(
    input wire clk,rst,en,
    input wire signed [17:0] xi,xq,
    output reg signed [16:0] yi,yq,
    output reg valid
);
    reg signed [15:0] coeff [0:255];
    initial $readmemh("rtl/lp.hex",coeff);
    // 5-point boxcar at 50 kS/s has nulls at 10 and 20 kHz (folded LO
    // and 2*LO). Each weight is round(65536*256/250/5) in Q16.
    localparam [7:0] LAST_TAP = SHORT_FIR ? 8'd4 : 8'd160;
    localparam [7:0] OFFSET = HISTORY_DELAY[7:0];
    reg signed [17:0] hist_i [0:255], hist_q [0:255];
    reg [7:0] wr, rd, k, filled;
    wire signed [15:0] weight = SHORT_FIR ? 16'sd13422 : coeff[k];
    reg busy, read_ok, mul_ok, last_r, last_m;
    reg signed [17:0] ri,rq;
    reg signed [15:0] h;
    reg signed [33:0] pi,pq;
    reg signed [39:0] acc_i,acc_q;
    wire signed [39:0] sum_i = acc_i + {{6{pi[33]}},pi};
    wire signed [39:0] sum_q = acc_q + {{6{pq[33]}},pq};
    always @(posedge clk) begin
        if (en) begin hist_i[wr]<=xi; hist_q[wr]<=xq; end
        ri<=hist_i[rd]; rq<=hist_q[rd];
        h <= (k+OFFSET<filled) ? weight : 16'sd0;
        pi<=ri*h; pq<=rq*h;
        if (rst) begin
            wr<=0; rd<=0; k<=0; filled<=0; busy<=0;
            read_ok<=0; mul_ok<=0; last_r<=0; last_m<=0;
            valid<=0; yi<=0; yq<=0; acc_i<=0; acc_q<=0;
        end else begin
            read_ok<=busy; mul_ok<=read_ok;
            last_r<=busy && k==LAST_TAP; last_m<=last_r;
            valid<=last_m;
            if (en) begin
                // Start from an older sample for fixed-frequency alignment.
                rd<=wr-OFFSET; wr<=wr+8'd1;
                if (filled<LAST_TAP+OFFSET+8'd1) filled<=filled+8'd1;
                busy<=1; k<=0;
                acc_i<=40'sd32768; acc_q<=40'sd32768; // Q16 rounding
            end else if (busy) begin
                rd<=rd-8'd1;
                if (k==LAST_TAP) busy<=0;
                else k<=k+8'd1;
            end
            if (mul_ok) begin
                acc_i<=sum_i; acc_q<=sum_q;
                if (last_m) begin yi<=sum_i[32:16]; yq<=sum_q[32:16]; end
            end
        end
    end
endmodule

// Exact integer floor(sqrt(i^2 + q^2)), trial bits from MSB to LSB.
// The square and comparison use separate clocks. 1000 cycles available.
module magnitude(
    input wire clk,rst,en,
    input wire signed [16:0] i_in,q_in,
    output reg [16:0] value,
    output reg valid
);
    reg [33:0] ii,qq,power2,trial2;
    reg [16:0] root,mask;
    reg [1:0] state;
    wire [16:0] trial = root | mask;
    wire [16:0] chosen = (trial2<=power2) ? trial : root;
    always @(posedge clk) begin
        valid<=0;
        if (rst) begin state<=0; value<=0; end
        else case (state)
            0: if (en) begin ii<=i_in*i_in; qq<=q_in*q_in; state<=1; end
            1: begin power2<=ii+qq; root<=0; mask<=17'h10000; state<=2; end
            2: begin trial2<=trial*trial; state<=3; end
            3: begin
                root<=chosen; mask<=mask>>1;
                if (mask==1) begin value<=chosen; valid<=1; state<=0; end
                else state<=2;
            end
        endcase
    end
endmodule
