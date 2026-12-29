`timescale 1ns/1ps
module sync_tb;
 reg clk=0,reset_n=0;
 always #10 clk=~clk;
 reg [3:0] keys=15;
 wire ad;
 wire [7:0] dac;
 iq_am #(.DEBOUNCE(20)) dut(.sys_clk(clk),.sys_rst_n(reset_n),.key(keys),.ad_data(8'd128),
 .ad_clk(ad),.dac_clk(),.dac_data(dac),.rgb_tft(),.hsync(),.vsync(),.tft_clk(),.tft_bl(),.tft_de(),.ctp_scl(),.ctp_rst_n(),.ctp_sda(),.ctp_int());
 reg [15:0] reference[0:399];
 integer f,k,base;
 initial begin
    repeat(10) @(negedge clk); reset_n=1;
    repeat(4) @(posedge ad); keys=7; repeat(4) @(posedge ad); keys=15;
    if(dut.mode!==4 || dut.demo!==1) $fatal(1,"KEY4");
    for(f=0;f<4;f++) begin
        @(posedge dut.monitor.ready); #1;
        if(!dut.monitor.locked) $fatal(1,"unlocked");
        base=dut.monitor.bank?0:512;
        for(k=0;k<400;k++) begin
            if($isunknown(dut.monitor.ram[base+k])) $fatal(1,"missing sample");
            if(f==0) reference[k]=dut.monitor.ram[base+k];
            else if(reference[k]!==dut.monitor.ram[base+k]) $fatal(1,"moved %d",k);
        end
        $display("frame %d first=%h time=%t",f,reference[0],$time);
        if(reference[0][7:0]<132 || reference[0][7:0]>139 || reference[8][7:0]<225) $fatal(1,"alignment");
    end
    $display("PASS: four independent full-speed ADC captures match all 400 columns");
    $finish;
 end
 initial #90000000 $fatal(1,"timeout");
endmodule
