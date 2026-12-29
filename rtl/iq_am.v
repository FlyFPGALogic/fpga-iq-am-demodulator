// EmbedFire EP4CE10 Pro J26, AD9280 + AD9708 parallel module.
// FILTER_MODE: 0 original, 1 low latency, 2 one period at 375 Hz (external).
//              3 low latency with 375 Hz triangle prediction (DEMOD only).
//              4 variable-frequency triangle tracking and multi-trace TFT.
module iq_am #(parameter integer DEBOUNCE=500000, parameter DEFAULT_DEMO=1,
               parameter integer FILTER_MODE=0)(
    input wire sys_clk,sys_rst_n,
    input wire [3:0] key,
    input wire [7:0] ad_data,
    output wire ad_clk,dac_clk,
    output reg [7:0] dac_data,
    output wire [15:0] rgb_tft,
    output wire hsync,vsync,tft_clk,tft_bl,tft_de,ctp_scl,ctp_rst_n,
    inout wire ctp_sda,ctp_int
);
    reg [2:0] startup = 3'b000;
    always @(posedge sys_clk or negedge sys_rst_n)
        if (!sys_rst_n) startup<=0;
        else startup<={startup[1:0],1'b1};
    wire rst = !startup[2];
    reg [3:0] key_meta, buttons;
    reg [4:0] divider;
    reg io_clk;
    reg [7:0] adc_code;
    reg sample;
    // Only the tracking revision uses a live input switch.
    reg select_meta,select_sync,demo,mask4;
    wire switch_input;
    reg flushing;
    wire path_rst=rst || switch_input || flushing;
    always @(posedge sys_clk) begin
        select_meta<=key[3]; select_sync<=select_meta;
        if(FILTER_MODE==4) begin
            mask4<=0;
            if(rst) demo<=0;
            else if(switch_input) demo<=!demo;
        end else begin
            if(rst) begin demo<=DEFAULT_DEMO && select_sync; mask4<=!select_sync; end
            else if(divider==10 && buttons[3]) mask4<=0;
        end
        // Flush through a DAC write boundary, keeping all clocks running.
        if(rst) flushing<=0;
        else if(switch_input) flushing<=1;
        else if(divider==12) flushing<=0;
    end
    wire [7:0] simulated;
    wire sync_mark;
    reg adc_mark,dac_mark;
    wire [9:0] tone;
    wire bypass;
    wire [7:0] reference;
    am_source #(.ADC_MODEL(FILTER_MODE==4)) generator(sys_clk,path_rst,divider==12,simulated,sync_mark,tone,reference);
    // Match both adc_code and the ADC passthrough register.
    always @(posedge sys_clk) begin
        if(path_rst) begin adc_mark<=0; dac_mark<=0; end
        else if(divider==12) begin adc_mark<=sync_mark; dac_mark<=adc_mark; end
    end
    assign ad_clk=io_clk;
    assign dac_clk=io_clk;
    // Chip clocks rise at count 0. Capture ADC and change DAC at count 12,
    // 240 ns after the rising edge and 260 ns before the next rising edge.
    always @(posedge sys_clk) begin
        if (rst) begin
            key_meta<=15; buttons<=15; divider<=0; io_clk<=0;
            adc_code<=128; sample<=0;
        end else begin
            key_meta<=key; buttons<=key_meta;
            divider <= (divider==24) ? 5'd0 : divider+5'd1;
            sample <= divider==12 && !path_rst;
            if (divider==0) io_clk<=1;
            if (divider==12) begin io_clk<=0; adc_code<=path_rst ? 8'd128 : demo ? simulated : ad_data; end
        end
    end

    wire [2:0] mode;
    wire [2:0] scale;
    wire zoom,hold,touch;
    wire [9:0] tx,ty;
    wire [3:0] contacts;
    touch_panel #(.MS(50000),.QUARTER(140)) panel(
        .clk(sys_clk),.rst_n(!rst),.scl(ctp_scl),.sda(ctp_sda),.irq(ctp_int),
        .reset_n(ctp_rst_n),.status(),.event_valid(touch),.raw_x(tx),.raw_y(ty),.count(contacts));
    controls #(DEBOUNCE,FILTER_MODE==4) ui(sys_clk,rst,{buttons[3] | mask4,buttons[2:0]},
            touch,contacts,tx,ty,mode,scale,zoom,hold,demo,tone,bypass,switch_input);
    // Tag the registered data with the mode used on its write edge.
    reg [2:0] source;
    always @(posedge sys_clk) if(rst) source<=0; else if(divider==12) source<=mode;
    wire signed [16:0] i_bb,q_bb;
    wire [16:0] envelope;
    wire bb_valid,env_valid;
    // 51 extra samples at 50 kS/s add 1020 us to the original ~1646.75 us.
    localparam integer HISTORY_DELAY = (FILTER_MODE==2) ? 51 : 0;
    // In TRIO demo, include the same three converter cycles seen by the
    // predictor on real hardware. Keep the raw ADC display tap unchanged.
    reg [7:0] pipe_a,pipe_b,pipe_c;
    always @(posedge sys_clk) begin
        if(path_rst) begin pipe_a<=128; pipe_b<=128; pipe_c<=128; end
        else if(sample) begin pipe_a<=adc_code; pipe_b<=pipe_a; pipe_c<=pipe_b; end
    end
    wire [7:0] iq_input=(FILTER_MODE==4 && demo) ? pipe_c : adc_code;
    iq_core #(.SHORT_FIR(FILTER_MODE==1 || FILTER_MODE==3 || FILTER_MODE==4), .HISTORY_DELAY(HISTORY_DELAY))
        core(sys_clk,path_rst,sample,iq_input,i_bb,q_bb,bb_valid,envelope,env_valid);
    wire signed [17:0] ac;
    wire ac_valid;
    remove_dc #(.WARMUP(161+HISTORY_DELAY)) dc(sys_clk,path_rst,env_valid,envelope,ac,ac_valid);

    // Convert signed Q8 to offset binary. Saturate instead of wrapping.
    function [7:0] to_dac;
        input signed [18:0] v;
        reg signed [19:0] rounded;
        begin
            rounded = {v[18],v} + 20'sd32896;
            if (rounded<0) to_dac=0;
            else if (rounded>=65536) to_dac=255;
            else to_dac=rounded[15:8];
        end
    endfunction
    wire signed [17:0] demod;
    wire signed [17:0] baseband;
    wire tracking;
    wire no_mod=FILTER_MODE==4 && demo && tone==0;
    generate if (FILTER_MODE==4) begin : adaptive
        tri_tracker tracker(sys_clk,path_rst || no_mod,env_valid,divider==12,envelope,ac,baseband,demod,tracking);
    end else if (FILTER_MODE==3) begin : compensated
        assign baseband=ac;
        assign tracking=0;
        triangle_lead lead(sys_clk,rst,ac_valid,divider==12,ac,demod);
    end else begin : direct
        assign baseband=ac;
        assign tracking=0;
        assign demod=ac;
    end endgenerate
    wire signed [18:0] am_scaled = bypass ? {baseband,1'b0} : {demod,1'b0}; // x2
    reg [7:0] am_view,ref_view;
    always @(posedge sys_clk) begin
        if(path_rst) begin am_view<=128; ref_view<=128; end
        else if(demo && divider==24) begin
            // The generator is already stable for the upcoming DAC edge.
            am_view<=simulated; ref_view<=reference;
        end else if(!demo && divider==12) begin
            am_view<=ad_data; ref_view<=to_dac({baseband,1'b0});
        end
    end
    wire signed [18:0] i_scaled = {{2{i_bb[16]}},i_bb};
    wire signed [18:0] q_scaled = {{2{q_bb[16]}},q_bb};
    wire [17:0] env_round = {1'b0,envelope}+18'd64;
    wire [7:0] env_code=(|env_round[17:15]) ? 8'd255 : env_round[14:7];
    // Snapshot both mixer outputs on the DAC write edge. The envelope
    // triggers the shared capture even when either projection is zero.
    reg [7:0] i_view,q_view,env_view;
    wire iq_page=FILTER_MODE==4 && (source==1 || source==2);
    scope #(.MULTI(FILTER_MODE==4)) monitor(sys_clk,rst,demo,dac_mark,divider==0 && !path_rst,
                  iq_page ? env_view : dac_data,source,scale,zoom,hold,
                  rgb_tft,hsync,vsync,tft_clk,tft_bl,tft_de,
                  iq_page ? i_view : am_view,iq_page ? q_view : ref_view,tone,bypass,tracking);
    always @(posedge sys_clk) begin
        if (rst || (divider==12 && path_rst)) begin dac_data<=128; i_view<=128; q_view<=128; env_view<=0; end
        else if (divider==12) begin
            i_view<=to_dac(i_scaled);
            q_view<=to_dac(q_scaled);
            env_view<=env_code;
            if (mode==1) dac_data<=to_dac(i_scaled);
            else if (mode==2) dac_data<=to_dac(q_scaled);
            else if (mode==3) dac_data<=env_code;
            else if (mode==4) dac_data<=adc_code;
            else dac_data<=no_mod ? 8'd128 : to_dac(am_scaled);
        end
    end
endmodule

// Subtract mean of last 400 envelopes (8 ms = three 375 Hz cycles).
// Suppress startup transient until a full window of settled FIR data exists.
module remove_dc #(parameter integer WARMUP=161)(
    input wire clk,rst,en,
    input wire [16:0] env_in,
    output reg signed [17:0] ac,
    output reg valid
);
    reg [16:0] ring [0:399];
    reg [16:0] oldest,current;
    reg [8:0] addr;
    reg [7:0] warmup;
    reg full;
    reg [25:0] total;
    reg [33:0] mean_product;
    reg [1:0] pipe;
    wire accept = en && warmup==WARMUP;
    // Read is done ahead of the write (addr is stable for 1000 clocks).
    always @(posedge clk) begin
        oldest<=ring[addr];
        if (accept) ring[addr]<=env_in;
        if (rst) begin
            addr<=0; warmup<=0; full<=0; total<=0;
            pipe<=0; ac<=0; valid<=0;
        end else begin
            valid<=pipe[1];
            pipe<={pipe[0],accept && (full || addr==399)};
            if (en && warmup<WARMUP) warmup<=warmup+8'd1;
            if (accept) begin
                current<=env_in;
                total<=total+{9'd0,env_in}-(full ? {9'd0,oldest} : 26'd0);
                if (addr==399) begin addr<=0; full<=1; end
                else addr<=addr+9'd1;
            end
            // (total / 512) * (512 / 400), reciprocal in Q16
            mean_product<=total[25:9]*17'd83886;
            if (pipe[1]) ac<=$signed({1'b0,current})-$signed(mean_product[33:16]);
        end
    end
endmodule
