`timescale 1ns/1ps
module keys_tb;
    reg clk=0,rst_n=0;
    reg [3:0] key=15;
    reg [7:0] adc=128;
    wire ad,da;
    wire [7:0] dac;
    integer n=0,changes=0,pred_changes=0;
    time last_edge=0;
    reg [7:0] expected_raw;
    always @(posedge clk) if(dut.divider==12) expected_raw<=dut.to_dac({dut.baseband,1'b0});
    real t;
    always #10 clk=~clk;
    iq_am #(.FILTER_MODE(4),.DEBOUNCE(20)) dut(.sys_clk(clk),.sys_rst_n(rst_n),.key(key),
        .ad_data(adc),.ad_clk(ad),.dac_clk(da),.dac_data(dac),.rgb_tft(),.tft_clk(),
        .tft_de(),.hsync(),.vsync(),.tft_bl(),.ctp_scl(),.ctp_rst_n(),.ctp_sda(),.ctp_int());
    always @(posedge ad) begin
        if(last_edge!=0 && $time-last_edge!=500) $fatal(1,"converter clock glitch");
        last_edge=$time;
        t=n/2e6;
        adc<=#25 $rtoi(128.5+(60+30.55775*$asin($sin(6.28318530718*500*t)))*$cos(6.28318530718*60000*t));
        n++;
    end
    always @(dut.demo) if(!dut.rst) changes++;
    always @(dut.bypass) if(!dut.rst) pred_changes++;
    task automatic push(input integer k);
        begin
            @(negedge clk);
            key[k]=0; repeat(10) @(negedge clk);
            key[k]=1; repeat(6) @(negedge clk);
            key[k]=0; repeat(250) @(negedge clk);
            key[k]=1; repeat(7) @(negedge clk);
            key[k]=0; repeat(5) @(negedge clk);
            key[k]=1; repeat(40) @(negedge clk);
        end
    endtask
    task automatic tap;
        begin
            @(negedge clk); force dut.touch=1; force dut.contacts=1;
            @(negedge clk); force dut.contacts=0; @(negedge clk);
            release dut.touch; release dut.contacts;
        end
    endtask
    task automatic check_clean;
        begin
            if(dut.hold || dut.monitor.visible || dut.monitor.view_valid || dut.monitor.lag_valid ||
               dut.tracking || dut.ac_valid || dut.mode!=6 || dac!==128) $fatal(1,"stale source data");
        end
    endtask
    initial begin
        repeat(12) @(negedge clk); rst_n=1;
        repeat(80) @(negedge clk);
        if(dut.demo!==0 || dut.bypass!==0 || dut.mode!==6) $fatal(1,"power up");
        repeat(50000) @(posedge ad);
        if(!dut.tracking || !dut.monitor.view_valid || !dut.monitor.visible) $fatal(1,"external capture");
        force dut.tx=420; force dut.ty=246; tap();
        if(!dut.hold) $fatal(1,"hold");
        push(3); check_clean();
        if(changes!=1 || dut.demo!==1 || dut.bypass) $fatal(1,"KEY4");
        repeat(50000) @(posedge ad);
        $display("demo first frame track=%b valid=%b phase=%0d live=%b/%0d",dut.tracking,dut.monitor.view_valid,dut.monitor.view_phase,dut.monitor.lag_valid,dut.monitor.phase100);
        // Allow a second frame for the two-period meter after a source change.
        repeat(36000) @(posedge ad);
        $display("demo second frame track=%b valid=%b phase=%0d",dut.tracking,dut.monitor.view_valid,dut.monitor.view_phase);
        if(!dut.tracking || !dut.monitor.view_valid || dut.monitor.view_phase>50) $fatal(1,"demo reacquire");
        push(2);
        if(!dut.bypass || !dut.demo || dut.mode!=6 || pred_changes!=1) $fatal(1,"KEY3");
        repeat(10000) begin
            @(posedge ad);
            if(dac!==expected_raw) $fatal(1,"bypass output");
        end
        force dut.tx=200; force dut.ty=16; tap();
        if(dut.bypass || pred_changes!=2) $fatal(1,"touch PRED");
        push(2);
        if(!dut.bypass || pred_changes!=3) $fatal(1,"KEY3 after touch");
        force dut.tx=62; force dut.ty=205; tap();
        if(dut.tone!=100 || dut.scale!=2) $fatal(1,"slider");
        push(3); check_clean();
        if(dut.demo || !dut.bypass || dut.scale!=1 || changes!=2) $fatal(1,"return to ADC");
        push(2);
        repeat(80000) @(posedge ad);
        if(dut.bypass || !dut.tracking || !dut.monitor.view_valid || !dut.monitor.view_neg) $fatal(1,"external reacquire");
        push(3);
        if(!dut.demo || dut.tone!=100 || dut.scale!=2) $fatal(1,"restore demo");
        push(0); push(2); push(3);
        if(dut.mode!=1 || dut.demo || !dut.bypass) $fatal(1,"switch in IQ");
        key=3; rst_n=0; repeat(20) @(negedge clk); last_edge=0; rst_n=1;
        repeat(120) @(negedge clk); key=15; repeat(60) @(negedge clk);
        if(dut.demo || dut.bypass || dut.mode!=6) $fatal(1,"keys held during reset");
        $display("PASS: external default, KEY3/4 debounce, continuous clocks, live source changes, fresh measurements, HOLD and PRED");
        $finish;
    end
    initial #135000000 $fatal(1,"timeout");
endmodule
