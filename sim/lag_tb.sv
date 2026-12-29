`timescale 1ns/1ps
module lag_tb;
    reg clk=0,rst=1,en=0;
    reg [7:0] x,y;
    wire valid,neg;
    wire [14:0] angle,delay10;
    always #10 clk=~clk;
    lag_meter dut(clk,rst,en,x,y,valid,neg,angle,delay10);
    function automatic integer triangle(input integer pos,period,amp);
        integer u;
        begin
            u=(pos+period)%period;
            if(2*u>period) u=period-u;
            triangle=128-amp+(4*u*amp+period/2)/period;
        end
    endfunction
    task automatic measure(input integer period,skew);
        integer i,wrapped;
        real dt,deg,err;
        begin
            rst=1; repeat(4) @(negedge clk); rst=0;
            for(i=0;i<period*7;i++) begin
                x=triangle(i,period,92); y=triangle(i-skew,period,74);
                en=1; @(negedge clk); en=0; repeat(3) @(negedge clk);
            end
            wrapped=2*skew>period ? skew-period : skew;
            dt=(neg?-1.0:1.0)*delay10/10;
            deg=(neg?-1.0:1.0)*angle/100;
            $display("N=%d shift=%d dt=%.1f us angle=%.2f deg valid=%b",period,skew,dt,deg,valid);
            if(valid!==1 || $isunknown({neg,angle,delay10})) $fatal(1,"invalid");
            err=deg-360.0*wrapped/period;
            if(err>0.08 || err< -0.08 || dt>wrapped*0.5+0.4 || dt<wrapped*0.5-0.4)
                $fatal(1,"wrong sign or scale");
        end
    endtask
    // Collapse idle clocks for a long-period counter and DFT overflow test.
    task automatic slow_meter;
        integer i;
        begin
            rst=1; repeat(4) @(negedge clk); rst=0;
            en=1;
            for(i=0;i<6800000;i++) begin
                x=triangle(i,2000000,112);
                y=triangle(i-4000,2000000,112);
                @(negedge clk);
            end
            en=0;
            $display("1 Hz delay10=%0d angle100=%0d valid=%b",delay10,angle,valid);
            if(valid!==1 || neg || angle<71 || angle>73 || delay10<19900 || delay10>20100)
                $fatal(1,"1 Hz measurement");
        end
    endtask
    initial begin
        measure(4000,0);
        measure(4000,200);
        measure(4000,-200);
        measure(5333,168);
        measure(2667,-168);
        measure(20000,168);
        measure(40000,-200);
        measure(4000,1500);
        measure(4000,3000);
        repeat(6500) begin
            x=128; y=128; en=1; @(negedge clk); en=0; repeat(3) @(negedge clk);
        end
        if(valid!==0) $fatal(1,"stale reading");
        slow_meter();
        $display("PASS: signed delay, quadrature, phase wrapping and timeout");
        $finish;
    end
endmodule
