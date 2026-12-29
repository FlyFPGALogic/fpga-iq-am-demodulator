`timescale 1ns/1ps
module iq_pair_tb;
    reg clk=0,rst_n=0;
    reg [3:0] key=15;
    reg [7:0] adc=128;
    wire [15:0] rgb;
    wire [7:0] dac;
    wire ad,pclk,de;
    integer n=0;
    real t;
    always #10 clk=~clk;
    iq_am #(.FILTER_MODE(4),.DEBOUNCE(20)) dut(.sys_clk(clk),.sys_rst_n(rst_n),.key(key),
        .ad_data(adc),.ad_clk(ad),.dac_clk(),.dac_data(dac),.rgb_tft(rgb),.tft_clk(pclk),
        .tft_de(de),.hsync(),.vsync(),.tft_bl(),.ctp_scl(),.ctp_rst_n(),.ctp_sda(),.ctp_int());
    // Phase-aligned external AM should be almost entirely on I.
    always @(posedge ad) if(!dut.demo) begin
        t=n/2e6;
        adc<=#25 $rtoi(128.5+(60+30.55775*$asin($sin(6.28318530718*500*t)))*$cos(6.28318530718*60000*t));
        n++;
    end
    task automatic button(input integer k);
        begin
            key[k]=0; repeat(4) @(posedge ad);
            key=15; repeat(4) @(posedge ad);
        end
    endtask
    task automatic capture(input string path,input bit iq);
        integer fd,p,i_points,q_points,x,y;
        begin
            // The initial 10 ms free-run also fills the first extrema
            // window. Inspect the first frame with a qualified trigger.
            do @(posedge dut.monitor.ready); while(!dut.monitor.locked);
            @(posedge dut.monitor.frame);
            fd=$fopen(path,"w"); p=0; i_points=0; q_points=0;
            repeat(525*286) begin
                @(posedge pclk);
                if(de) begin
                    if($isunknown(rgb)) $fatal(1,"X in RGB");
                    x=p%480; y=p/480;
                    if(x<400 && y>=32 && y<224) begin
                        if(rgb==16'hfe69 && y<128) i_points++;
                        if(rgb==16'h36fa && (!iq || y>=128)) q_points++;
                    end
                    $fdisplay(fd,"%04h",rgb); p++;
                end
            end
            $fclose(fd);
            if(p!=130560 || dut.monitor.view_rate!==1 || !dut.monitor.visible) $fatal(1,"frame/timebase");
            if(iq) begin
                $display("I pp=%0d Q pp=%0d pixels=%0d,%0d",dut.monitor.i_span,dut.monitor.q_span,i_points,q_points);
                if(i_points<400 || q_points<400 || !dut.monitor.view_lock) $fatal(1,"IQ capture");
                if(dut.monitor.i_span<70 || dut.monitor.i_span>81 ||
                   dut.monitor.q_span<75 || dut.monitor.q_span>86) $fatal(1,"IQ amplitudes");
            end else begin
                $display("ADC envelope pixels=%0d",q_points);
                if(q_points<20000 || !dut.monitor.view_lock) $fatal(1,"ADC envelope");
            end
        end
    endtask
    initial begin
        repeat(15) @(negedge clk); rst_n=1;
        repeat(20) @(posedge ad); button(3); button(0);
        if(dut.mode!==1 || dac!==dut.i_view) $fatal(1,"KEY1 DAC");
        capture("sim/iq_pair.hex",1);
        button(1);
        if(dut.mode!==2 || dac!==dut.q_view || !dut.monitor.visible) $fatal(1,"KEY2 DAC");
        // From I/Q the next two SOURCE taps visit ENV and ADC.
        force dut.tx=40; force dut.ty=246; force dut.touch=1;
        repeat(2) begin
            @(negedge clk); force dut.contacts=1;
            @(negedge clk); force dut.contacts=0; @(negedge clk);
        end
        release dut.tx; release dut.ty; release dut.touch; release dut.contacts;
        if(dut.mode!==4 || dut.scale!==1) $fatal(1,"ADC scale");
        capture("sim/adc500.hex",0);
        rst_n=0; n=0; repeat(15) @(negedge clk); rst_n=1;
        repeat(50) @(posedge ad); key=15; repeat(10) @(posedge ad);
        if(dut.demo!==0 || dut.mode!==6) $fatal(1,"external boot");
        button(1);
        repeat(2) @(posedge dut.monitor.frame); repeat(10) @(posedge ad);
        $display("External I pp=%0d Q pp=%0d",dut.monitor.i_span,dut.monitor.q_span);
        if(dut.monitor.q_span>3 || dut.monitor.i_span<90 || !dut.monitor.view_lock)
            $fatal(1,"zero quadrature, envelope trigger");
        $display("PASS: shared I/Q frame, DAC keys, 500 us/div ADC, external weak Q");
        $finish;
    end
    initial #160000000 $fatal(1,"timeout");
endmodule
