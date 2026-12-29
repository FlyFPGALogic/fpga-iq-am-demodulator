`timescale 1ns/1ps
module ext_tb;
 reg clk=0,rst=1;
 always #10 clk=~clk;
 integer n=0,hits=0;
 reg [7:0] data=128;
 reg [1:0] kind=0;
 real a;
 scope dut(clk,rst,1'b0,1'b0,1'b1,data,3'd4,3'd0,1'b0,1'b0,,,,,,,8'd0,8'd0,10'd375,1'b0,1'b0);
 always @(negedge clk) begin
    a=kind==1 ? 80.0 : (kind==2 ? 0.0 : 70.0-56.0*$cos(6.28318530718*375*n/2e6));
    data=$rtoi(128.5+a*$cos(6.28318530718*60000*n/2e6));
    n++;
 end
 always @(posedge clk) if(!rst && dut.pp>100 && dut.env_hit && kind==0) begin
    if(a<89 || a>102) $fatal(1,"wrong envelope %f",a);
    hits++;
 end
 initial begin
    repeat(6) @(negedge clk); rst=0;
    repeat(480000) @(negedge clk);
    if(hits<80 || dut.hz!==60000) $fatal(1,"hits=%d hz=%d",hits,dut.hz);
    $display("external AM hits=%d Hz=%d",hits,dut.hz);
    rst=1; kind=1; repeat(6) @(negedge clk); rst=0;
    repeat(21000) @(negedge clk);
    // Swap the startup AUTO frame after the first 10 ms extrema window.
    force dut.frame=1; @(negedge clk); release dut.frame;
    repeat(19000) @(negedge clk);
    if(!dut.ready || !dut.locked) $fatal(1,"carrier fallback");
    rst=1; kind=2; repeat(6) @(negedge clk); rst=0;
    repeat(21000) @(negedge clk);
    if(!dut.ready || dut.locked) $fatal(1,"auto fallback");
    $display("PASS: AM envelope, carrier frequency, CW and no-signal fallback");
    $finish;
 end
endmodule
