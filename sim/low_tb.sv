`timescale 1ns/1ps
// Exercise long half-periods at the tracker input. Accelerate the idle
// clocks between envelope samples and check the first DAC prediction.
module low_tb;
    reg clk=0,rst=1,en=0;
    reg [16:0] env;
    wire signed [17:0] raw,pred;
    wire tracking;
    tri_tracker dut(clk,rst,en,1'b0,env,18'sd0,raw,pred,tracking);
    always #5 clk=~clk;
    localparam real PI=3.141592653589793;
    task automatic check(input integer f,quant);
        integer i,N,miss;
        real w,ph,ss,cs,e,rms,lag,y,v;
        begin
            rst=1; repeat(5) @(negedge clk); rst=0;
            N=$rtoi(50000.0/f+0.5); w=2*PI*f/50000;
            ss=0; cs=0; rms=0; miss=0;
            for(i=0;i<4*N;i++) begin
                ph=w*i;
                v=70+56*2/PI*$asin($sin(ph-3.7*w));
                env=quant ? 256*$rtoi(v+0.5) : $rtoi(v*256+0.5);
                en=1; @(negedge clk); en=0; repeat(15) @(negedge clk);
                if(i>=2*N) begin
                    if(!tracking || $isunknown(pred)) miss++;
                    y=$itor($signed(pred))/256;
                    ss+=y*$sin(ph); cs+=y*$cos(ph);
                    e=y-56*2/PI*$asin($sin(ph)); rms+=e*e;
                end
            end
            lag=$atan2(-cs,ss)*180/PI; rms=$sqrt(rms/(2*N));
            $display("f=%0d quant=%0d lag=%0.4f rms=%0.3f miss=%0d",f,quant,lag,rms,miss);
            if(miss || rms>1.3 || lag>0.6 || lag< -0.6) $fatal(1,"low frequency prediction");
        end
    endtask
    initial begin
        check(250,1); check(100,1); check(50,1); check(10,1);
        check(5,1); check(2,1); check(1,1); check(1,0);
        $display("PASS: slow ramps and quantized plateaus");
        $finish;
    end
endmodule
