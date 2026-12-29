`timescale 1ns/1ps
module scope_tb;
 reg clk=0,rst=1;
 always #10 clk=~clk;
 integer k=0,fd,n=0;
 wire [15:0] rgb;
 wire hs,vs,pclk,bl,de;
 // Accelerated sample enable. Keep the same sample sequence as 2 MS/s.
 integer phase=0;
 reg [7:0] data;
 always @(negedge clk) begin
    phase=(phase+3)%16000;
    data=48+(phase<8000?phase:16000-phase)/50;
 end
 reg freeze=0;
 scope dut(clk,rst,1'b1,1'b0,1'b1,data,3'd0,3'd1,1'b0,freeze,rgb,hs,vs,pclk,bl,de,8'd0,8'd0,10'd375,1'b0,1'b0);

 reg [3:0] keys=15,contacts=0;
 reg valid=0;
 reg [9:0] tx=0;
 wire [2:0] mode;
 wire [2:0] scale;
 wire zoom,hold;
 controls #(10) ui(clk,rst,keys,valid,contacts,tx,10'd244,mode,scale,zoom,hold,1'b1,,,);
 task automatic tap(input integer x);
    begin
        tx=x; valid=1; contacts=1; repeat(10) @(negedge clk);
        contacts=0; @(negedge clk); valid=0;
    end
 endtask
 initial begin
    repeat(10) @(negedge clk); rst=0;
    keys=14; repeat(6) @(negedge clk); keys=15; repeat(15) @(negedge clk);
    if(mode!==0) $fatal(1,"bounce");
    keys=14; repeat(70) @(negedge clk);
    if(mode!==1) $fatal(1,"long press");
    keys=13; repeat(20) @(negedge clk);
    if(mode!==2) $fatal(1,"direct");
    tap(50); tap(180); tap(300); tap(420);
    if(mode!==3 || scale!==2 || !zoom || !hold) $fatal(1,"touch");
    tap(420); if(hold) $fatal(1,"resume");
    repeat(2) @(posedge dut.frame); repeat(500) @(negedge clk);
    if(dut.freq!==24'h000375 || dut.a!==24'h000160) $fatal(1,"metrics %h %h",dut.freq,dut.a);
    fd=$fopen("sim/frame.hex","w");
    freeze=1;
    repeat(525*286) begin
        @(posedge pclk);
        if(de) begin
            if($isunknown(rgb)) $fatal(1,"unknown RGB");
            $fdisplay(fd,"%04h",rgb); n=n+1;
        end
    end
    $fclose(fd);
    if(n!=480*272 || dut.bank!==0 || !dut.view_lock) $fatal(1,"frame or freeze");
    $display("PASS: bounce, long press, direct switch, touch, 375 Hz, 160 pp, frame, hold");
    $finish;
 end
endmodule
