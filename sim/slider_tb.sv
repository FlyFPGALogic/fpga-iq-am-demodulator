`timescale 1ns/1ps
// Verify the phase accumulator independently of TFT frame rate and DSP.
module slider_tb;
    reg clk=0, rst=1, valid=0;
    reg [3:0] contacts=0;
    reg [9:0] x=0, y=202;
    wire [9:0] hz;
    wire [2:0] mode;
    wire [7:0] reference;
    controls #(10,1) ui(clk,rst,4'hf,valid,contacts,x,y,mode,,,,1'b1,hz,,);
    am_source src(clk,rst,1'b1,,,hz,reference);
    always #5 clk=~clk;
    integer expected=0, i, old_ref, samples=0;
    always @(posedge clk) if(!rst) begin
        expected=(expected+hz)%2000000;
        #1;
        if(src.phase*125+src.fraction!==expected || src.fraction>=125)
            $fatal(1,"phase discontinuity at %0d Hz sample %0d",hz,samples);
        if(hz!=0 && samples>4 && ($isunknown(reference) || reference>old_ref+2 || reference<old_ref-2))
            $fatal(1,"triangle jump");
        old_ref=reference;
        samples++;
    end
    task automatic point(input integer px,n,want);
        begin
            @(negedge clk); x=px; contacts=n; valid=1;
            @(negedge clk); valid=0;
            if(hz!==want) $fatal(1,"x=%0d got %0d expected %0d",px,hz,want);
        end
    endtask
    initial begin
        repeat(6) @(negedge clk); rst=0;
        // Reset changes amplitude to/from the explicit DC state, so check
        // continuity only between positive frequency settings.
        if(hz!=375) $fatal(1,"default");
        y=14;
        for(i=375;i>1;i--) begin
            point(345,1,i-1); point(345,0,i-1);
        end
        repeat(5600) @(negedge clk);
        for(i=2;i<=750;i++) begin
            point(445,1,i); point(445,0,i);
            repeat(5600) @(negedge clk);
        end
        y=202;
        for(i=750;i>=2;i=i-2) point(12+i/2,1,i);
        point(201,2,2); point(300,1,2); point(0,0,2);
        y=100; point(105,1,2); y=205; point(222,1,2); point(0,0,2);
        point(387,1,750); point(0,1,0); point(0,0,0);
        repeat(100) @(negedge clk);
        if(reference!==128) $fatal(1,"DC");
        $display("PASS: 751 integer frequencies, phase, DC, gesture capture, %0d samples",samples);
        $finish;
    end
endmodule
