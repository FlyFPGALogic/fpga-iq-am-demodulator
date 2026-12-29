`timescale 1ns/1ps
module trio_tb;
    reg clk=0,rst_n=0;
    reg [3:0] key=15;
    wire [15:0] rgb;
    wire pclk,de,ad;
    wire [7:0] dac;
    reg [7:0] adc=128;
    integer n=0,i,fd,pixels;
    real t;
    always #10 clk=~clk;
    iq_am #(.FILTER_MODE(4),.DEBOUNCE(20)) dut(.sys_clk(clk),.sys_rst_n(rst_n),.key(key),
        .ad_data(adc),.ad_clk(ad),.dac_clk(),.dac_data(dac),.rgb_tft(rgb),.tft_clk(pclk),
        .tft_de(de),.hsync(),.vsync(),.tft_bl(),.ctp_scl(),.ctp_rst_n(),.ctp_sda(),.ctp_int());
    always @(posedge ad) if(!dut.demo) begin
        t=(n-3)/2e6;
        adc<=#25 $rtoi(128.5+(60+30.55775*$asin($sin(6.28318530718*500*t)))*$cos(6.28318530718*60000*t));
        n++;
    end
    reg [9:0] tx,ty;
    reg [3:0] contacts;
    task automatic tap(input integer x,y);
        begin
            @(negedge clk); tx=x; ty=y; contacts=1;
            force dut.touch=1; force dut.tx=tx; force dut.ty=ty; force dut.contacts=contacts;
            repeat(4) @(negedge clk); contacts=0;
            repeat(3) @(negedge clk);
            release dut.touch; release dut.tx; release dut.ty; release dut.contacts;
        end
    endtask
    task automatic slide;
        integer j;
        begin
            @(negedge clk); tx=0; ty=202; contacts=1;
            force dut.touch=1; force dut.tx=tx; force dut.ty=ty; force dut.contacts=contacts;
            @(negedge clk);
            if(dut.tone!=0 || dut.hold) $fatal(1,"grab");
            for(j=12;j<=387;j++) begin
                tx=j; ty=202;
                @(negedge clk);
                if(dut.tone!=2*(j-12) || dut.monitor.reset_src)
                    $fatal(1,"drag at x=%0d",j);
            end
            tx=450; ty=250; @(negedge clk);
            if(dut.hold || dut.tone!=750) $fatal(1,"clamp / accidental tap");
            tx=293; ty=201; @(negedge clk);
            if(dut.tone!=562) $fatal(1,"return drag");
            contacts=0; @(negedge clk);
            release dut.touch; release dut.tx; release dut.ty; release dut.contacts;
            tap(445,14);
            if(dut.tone!=563) $fatal(1,"fine trim");
        end
    endtask
    task automatic raster(input string path);
        integer a,b,c,w;
        begin
            @(posedge dut.monitor.frame);
            fd=$fopen(path,"w"); pixels=0; a=0; b=0; c=0; w=0;
            repeat(525*286) begin
                @(posedge pclk);
                if(de) begin
                    if($isunknown(rgb)) $fatal(1,"unknown pixel");
                    if(dut.demo && pixels==205*480+12+dut.tone/2 && rgb!==16'h08e4) $fatal(1,"knob");
                    if(pixels%480<400 && pixels>=32*480 && pixels<(dut.demo?176:224)*480) case(rgb)
                        16'hfe69: a++;
                        16'h655f: b++;
                        16'h36fa: c++;
                        16'hefdf: w++;
                    endcase
                    $fdisplay(fd,"%04h",rgb); pixels++;
                end
            end
            $fclose(fd);
            $display("frame %s pixels=%0d traces=%0d %0d %0d white=%0d diff=%0d",path,pixels,a,b,c,w,dut.monitor.frame_diff);
            if(pixels!=480*272 || !dut.monitor.view_track) $fatal(1,"TFT frame or tracking");
            if(dut.mode==6) begin
                $display("lag: valid=%b negative=%b phase100=%0d time10=%0d",
                  dut.monitor.view_valid,dut.monitor.view_neg,dut.monitor.view_phase,dut.monitor.view_time);
                if(dut.monitor.view_valid!==1) $fatal(1,"lag invalid");
                if(dut.demo && dut.bypass && (dut.monitor.view_neg ||
                    dut.monitor.view_phase<2100 || dut.monitor.view_phase>2400 ||
                    dut.monitor.view_time<780 || dut.monitor.view_time>890)) $fatal(1,"bypass lag");
                if(dut.demo && !dut.bypass && (dut.monitor.view_phase>50 ||
                    dut.monitor.view_time>40)) $fatal(1,"compensated lag");
                if(!dut.demo && (!dut.monitor.view_neg || dut.monitor.view_phase<1300 ||
                    dut.monitor.view_phase>1700)) $fatal(1,"external lead");
                if(w==0 || a==0 || c==0 || b!=0 || !dut.monitor.visible) $fatal(1,"overlay colours");
                if(dut.bypass && (a<400 || c<400 || dut.monitor.frame_diff<15)) $fatal(1,"bypass diff");
                if(dut.demo && !dut.bypass && (w<400 || dut.monitor.frame_diff>5)) $fatal(1,"compensated diff");
                if(!dut.demo && (a<400 || c<400 || dut.monitor.frame_diff<8)) $fatal(1,"PRE COMP diff");
            end else if(a<400 || b<400 || c<400) $fatal(1,"TRIO colours");
        end
    endtask
    reg saved;
    reg [30:0] saved_lag;
    // Compare modulation supplied to the AM multiplier with the actual
    // DAC code, using the same time origin as the TFT. No phase shift.
    task automatic demo_check;
        real e,total,mx;
        integer dropped;
        begin
            total=0; mx=0; dropped=0;
            repeat(16000) begin
                @(posedge ad);
                e=$itor(dac)-$itor(dut.ref_view);
                if(!dut.tracking) dropped++;
                total+=e*e;
                if(e<0) e=-e;
                if(e>mx) mx=e;
            end
            $display("DEMO tone=%0d rms=%.3f max=%.3f missed=%0d",dut.tone,$sqrt(total/16000),mx,dropped);
            if(dropped || total/16000>4 || mx>8) $fatal(1,"demo error");
        end
    endtask
    initial begin
        repeat(12) @(negedge clk); rst_n=1;
        if(!$test$plusargs("external_only")) begin : demo_tests
        repeat(8) @(posedge ad);
        if(dut.demo!==0) $fatal(1,"external default");
        key=7; repeat(5) @(posedge ad); key=15;
        repeat(44000) @(posedge ad);
        demo_check();
        if(!dut.demo || dut.mode!=6 || dut.bypass || dut.tone!=375) $fatal(1,"startup");
        tap(342,14);
        if(dut.tone!=374) $fatal(1,"below 375");
        tap(445,14);
        if($test$plusargs("slow_demo")) begin
            tap(8,202); tap(345,14);
            repeat(1000) @(posedge ad);
            if(dut.tone!=0 || dut.tracking || dut.monitor.lag_valid || dut.ref_view!=128 || dac!=128)
                $fatal(1,"DC state");
            tap(445,14);
            if(dut.tone!=1 || dut.scale!=5) $fatal(1,"1 Hz fine trim");
            tap(62,202);
            if(dut.tone!=100 || dut.scale!=2) $fatal(1,"100 Hz scale");
            repeat(120000) @(posedge ad);
            demo_check();
            raster("sim/overlay100.hex");
            $display("PASS: DC, 1 Hz setting, 100 Hz AM to DAC and TFT");
            $finish;
        end
        raster("sim/overlay375.hex");
        if($test$plusargs("demo_check")) begin
            slide();
            repeat(22000) @(posedge ad);
            demo_check();
            tap(387,200);
            repeat(22000) @(posedge ad);
            demo_check();
            for(i=0;i<7;i++) begin
                if(i==2) continue;
                tap(45,248);
                if(dut.mode!=i || dut.scale!=1) $fatal(1,"SOURCE or default timebase");
            end
            $display("PASS: DEMO phase, amplitude, tuning, shared I/Q page and timebase");
            $finish;
        end
        tap(410,246); saved=dut.monitor.bank;
        saved_lag={dut.monitor.view_neg,dut.monitor.view_phase,dut.monitor.view_time};
        tap(116,14);
        if(dut.mode!=5 || !dut.hold) $fatal(1,"switch frozen capture");
        raster("sim/trio375.hex");
        if(saved!=dut.monitor.bank) $fatal(1,"changed frozen bank");
        if(saved_lag!=={dut.monitor.view_neg,dut.monitor.view_phase,dut.monitor.view_time})
            $fatal(1,"changed frozen lag");
        tap(116,14);
        slide();
        tap(445,14);
        if(dut.tone!=564) $fatal(1,"increment");
        tap(342,14);
        if(dut.tone!=563) $fatal(1,"decrement");
        repeat(44000) @(posedge ad);
        demo_check();
        raster("sim/overlay563.hex");
        tap(116,14);
        tap(394,200); tap(440,12);
        if(dut.tone!=750) $fatal(1,"maximum");
        repeat(14000) @(posedge ad);
        demo_check();
        raster("sim/trio750.hex");
        tap(116,14);
        if(dut.mode!=6) $fatal(1,"overlay toggle");
        tap(200,16);
        if(!dut.bypass) $fatal(1,"bypass");
        repeat(30000) @(posedge ad);
        raster("sim/overlay_off.hex");
        tap(116,14);
        raster("sim/trio_off.hex");
        tap(410,246); saved=dut.monitor.bank; @(posedge dut.monitor.frame);
        repeat(10) @(posedge ad);
        if(!dut.hold || saved!=dut.monitor.bank) $fatal(1,"hold");
        tap(410,246); tap(185,246); tap(300,246);
        if(dut.hold || !dut.zoom || dut.scale!=2) $fatal(1,"time/gain");
        tap(116,14);
        for(i=0;i<7;i++) begin
            if(i==2) continue; // I and Q share one SOURCE page
            tap(45,248);
            if(dut.mode!=i) $fatal(1,"source %0d",i);
            if(dut.scale!=1) $fatal(1,"default 500 us/div");
        end
        tap(45,248); tap(431,16);
        if(dut.mode!=5) $fatal(1,"return to TRIO");
        end
        key=15; rst_n=0; n=0; repeat(15) @(negedge clk); rst_n=1;
        repeat(10) @(posedge ad); key=15;
        repeat(60000) @(posedge ad);
        tap(410,16); tap(340,200);
        if(dut.demo || dut.tone!=375 || dut.mode!=6) $fatal(1,"external");
        raster("sim/overlay_ext.hex");
        tap(116,14);
        raster("sim/trio_ext.hex");
        if($test$plusargs("external_only")) $display("PASS: external ADC overlay and TRIO");
        else $display("PASS: overlay, shared freeze, multi-trace RGB565, demo tones, bypass, time, gain, hold, source and EXT");
        $finish;
    end
    initial #460000000 $fatal(1,"timeout");
endmodule
