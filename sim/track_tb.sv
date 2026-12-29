`timescale 1ns/1ps
module track_tb;
    localparam real PI=3.141592653589793;
    reg clk=0,rst_n=0;
    always #10 clk=~clk;
    reg [7:0] adc=128;
    wire [7:0] dac;
    wire ad,da;
    integer n=0,j,point,limit,miss,errors=0,warmup=32000;
    real transition_max=0, carrier_phase=0.67, glitch=0;
    real freq,phase=0,cf,peak,t,ref_y,step,ss,cs,se,maxerr,diff,y,gain,lag;
    reg [15:0] prng=1;
    // The physical ADC is selected on reset without any key presses.
    wire [3:0] keys=4'hf;
    iq_am #(.FILTER_MODE(4),.DEBOUNCE(20)) dut(
        .sys_clk(clk),.sys_rst_n(rst_n),.key(keys),.ad_data(adc),.ad_clk(ad),.dac_clk(da),.dac_data(dac),
        .rgb_tft(),.hsync(),.vsync(),.tft_clk(),.tft_bl(),.tft_de(),.ctp_scl(),.ctp_rst_n(),.ctp_sda(),.ctp_int());
    function automatic real triangle(input real p);
        triangle=2.0/PI*$asin($sin(p));
    endfunction
    // Continuous phase across frequency steps, ADC latency 3 clocks.
    reg [7:0] pipe0=128,pipe1=128,pipe2=128;
    integer code;
    always @(posedge ad) begin
        if(dut.demo!==0 || dut.mode!==6 || dut.bypass!==0) $fatal(1,"external boot or DAC selection");
        if(j==8) begin
            if(point<80000) freq=750.0-375.0*point/80000;
            else freq=375.0+375.0*(point-80000)/80000;
            step=2*PI*freq/2e6;
        end
        prng={prng[14:0],prng[15]^prng[13]^prng[12]^prng[10]};
        code=$rtoi(132.5+(50+peak*triangle(phase))*$cos(carrier_phase)
                  +(j==7 ? (prng[7:0]-127.5)/128.0 : 0));
        if(code<0 || code>255) $fatal(1,"overrange");
        adc<=#25 pipe2; pipe2=pipe1; pipe1=pipe0; pipe0=code;
        t=phase+step/2;
        if(j==1 && point<8000) begin
            diff=$signed({1'b0,dac})-128-2*peak*triangle(t);
            if(diff<0) diff=-diff;
            if(diff>transition_max) transition_max=diff;
        end
        if(j==9) begin
            diff=$signed({1'b0,dac})-128-2*peak*triangle(t);
            if(diff<0) diff=-diff;
            if(diff>glitch) glitch=diff;
            if(point>=12000 && (diff>5 || !dut.tracking)) errors++;
        end
        if(point>=warmup || j==8) begin
            if(da!==1 || $isunknown(dac)) $fatal(1,"DAC");
            if(!dut.tracking) miss++;
            ref_y=2*peak*triangle(t);
            y=$signed({1'b0,dac})-128;
            ss+=y*$sin(t); cs+=y*$cos(t);
            diff=y-ref_y;
            se+=diff*diff;
            if(diff<0) diff=-diff;
            if(diff>maxerr) maxerr=diff;
        end
        phase=phase+step; carrier_phase=carrier_phase+2*PI*cf/2e6;
        n++; point++;
    end
    initial begin
        repeat(10) @(negedge clk);
        for(j=-1;j<8;j++) begin
            case(j)
               -1: freq=100;
                0: freq=375;
                1: freq=750;
                2: freq=425;
                3: freq=500;
                4: freq=562.5;
                5: freq=625;
                6: freq=710;
                default: freq=750;
            endcase
            cf=j==7 ? 60100 : 60000;
            peak=j==6 ? 20 : 40;
            step=2*PI*freq/2e6;
            point=0; ss=0; cs=0; se=0; maxerr=0; miss=0;
            limit=$rtoi(2e6*4/freq+0.5);
            rst_n=1;
            warmup=j==-1 ? 50000 : 32000;
            repeat(warmup+limit) @(posedge ad);
            #100;
            lag=$atan2(-cs,ss)*180/PI;
            gain=2*$sqrt(ss*ss+cs*cs)/limit/(16*peak/(PI*PI));
            $display("f=%.1f Hz lag=%.4f deg gain=%.5f rms=%.4f max=%.3f inactive=%0d/%0d",
                freq,lag,gain,$sqrt(se/limit),maxerr,miss,limit);
            if(miss || lag>0.5 || lag< -0.5 || gain<0.98 || gain>1.02 ||
               se/limit>1.44 || maxerr>5) errors++;
        end
        $display("375 to 750 Hz step: worst first 4 ms error %.3f codes",transition_max);
        j=8; point=0; se=0; maxerr=0; miss=0; cf=60000;
        repeat(160000) @(posedge ad);
        #100;
        $display("750 to 375 to 750 Hz sweep in 80 ms: rms=%.4f max=%.3f inactive=%0d",
                 $sqrt(se/160000),maxerr,miss);
        if(se/160000>1.44 || maxerr>5 || miss) errors++;
        // Large carrier phase discontinuity is distinct from a baseband sweep.
        j=9; point=0; carrier_phase=carrier_phase+2.58;
        repeat(16000) @(posedge ad);
        #100;
        $display("carrier phase jump: max=%.3f codes, last 2 ms checked for recovery",glitch);
        j=10; peak=0;
        repeat(16000) @(posedge ad);
        if(dut.tracking || errors) $fatal(1,"tracking failures %d",errors);
        $display("PASS: stepped frequency, phase, distortion and loss of modulation");
        $finish;
    end
    initial #410000000 $fatal(1,"timeout");
endmodule
