module scope #(parameter MULTI=0)(input wire clk,rst,demo,dac_mark,en,input wire [7:0] data,input wire [2:0] mode,
 input wire [2:0] scale,input wire zoom,hold,
 output wire [15:0] rgb,output wire hs,vs,pclk,bl,de,
 input wire [7:0] am_data,ref_data,input wire [9:0] tone,input wire bypass,tracking);
 wire frame;
 wire [8:0] addr;
 reg [2:0] src;
 reg [2:0] rate;
 wire dc=MULTI && demo && tone==0;
 reg last_dc;
 reg [9:0] view_tone;
 reg last_bypass,last_demo,view_track;
 // TRIO and OVERLAY are two views of the same three-channel capture.
 // Preserve the frozen bank, trigger and frequency count on a view change.
 wire iq_mode=MULTI && (mode==1 || mode==2);
 wire same_capture=(MULTI && mode>=5 && src>=5) ||
                   (iq_mode && (src==1 || src==2));
 wire reset_src=rst || (mode!=src && !same_capture) ||
                (MULTI && (last_bypass!=bypass || last_demo!=demo));
 wire restart=reset_src || scale!=rate || dc!=last_dc;
 // Adaptive Schmitt trigger. Refresh extrema every 10 ms.
 reg [20:0] window;
 wire slow=MULTI && rate>=3;
 wire [20:0] window_end=slow ? 21'd1999999 : 21'd19999;
 reg [7:0] lo,hi,vmin,vmax;
 wire [7:0] mn=data<lo?data:lo;
 wire [7:0] mx=data>hi?data:hi;
 wire [8:0] sum={1'b0,vmin}+{1'b0,vmax};
 wire [7:0] mid=sum[8:1];
 wire [7:0] pp=vmax-vmin;
 // Narrow ADC hysteresis to count carriers through deep modulation.
 wire [7:0] hyst=(mode==4) ? {5'b0,pp[7:5]} : {3'b0,pp[7:3]};
 reg armed;
 wire crossing=armed && pp>=8 && data>=mid+hyst;
 reg [20:0] gate;
 reg [17:0] edges;
 reg [19:0] hz;
 reg measured;
 reg [1:0] settling;
 always @(posedge clk) begin
    src<=mode; rate<=scale; last_bypass<=bypass; last_dc<=dc; last_demo<=demo;
    if(reset_src || (MULTI && (scale>=3)!=slow)) begin
        window<=0; lo<=255; hi<=0; vmin<=128; vmax<=128;
        settling<=scale>=3 ? 1 : 3; gate<=0; edges<=0; hz<=0; measured<=0; armed<=0;
    end else if(en) begin
        if(window==window_end) begin
            window<=0; vmin<=mn; vmax<=mx; lo<=255; hi<=0;
        end else begin window<=window+1'b1; lo<=mn; hi<=mx; end
        if(pp<8 || crossing) armed<=0;
        else if(data<=mid-hyst) armed<=1;
        if(settling!=0) begin
            if(window==window_end) settling<=settling-1'b1;
        end else if(gate==(slow ? 21'd1999999 : 21'd399999)) begin
            hz<=slow ? ({2'b0,edges}+crossing) : ({2'b0,edges}+crossing)*20'd5;
            measured<=1; gate<=0; edges<=0;
        end else begin
            gate<=gate+1'b1;
            if(crossing) edges<=edges+1'b1;
        end
    end
 end
 // Capture min/max in each pixel column. Connect consecutive buckets.
 reg [15:0] ram[0:1023];
 reg bank,ready,visible,capturing,locked,view_lock;
 reg [21:0] timeout_count;
 wire [21:0] trigger_limit=rate>=5 ? 22'd2099999 : rate==4 ? 22'd1049999 :
                           rate==3 ? 22'd209999 : rate==2 ? 22'd41999 : 22'd19999;
 // External ADC: arm on a weak carrier cycle, then trigger on the
 // first rising crossing after a strong cycle. Keep frequency counting
 // independent of acquisition, including while a frame is held.
 reg [7:0] cycle_max;
 reg env_armed,have_cycle;
 wire [7:0] weak_level=mid+{2'b0,pp[7:2]};
 wire [7:0] strong_level=weak_level+{3'b0,pp[7:3]};
 wire env_hit=crossing && env_armed && cycle_max>=strong_level;
 always @(posedge clk) begin
    if(reset_src || mode!=4 || demo || pp<8) begin
        cycle_max<=0; env_armed<=0; have_cycle<=0;
    end else if(en) begin
        if(crossing) begin
            if(have_cycle && cycle_max<=weak_level) env_armed<=1;
            else if(env_hit) env_armed<=0;
            have_cycle<=1; cycle_max<=data;
        end else if(data>cycle_max) cycle_max<=data;
    end
 end
 // If the external input has no appreciable AM, use a carrier edge
 // after 8 ms. The existing 10 ms free-run timeout handles absent input.
 // Trigger on the actual modulation slope even between the old presets.
 reg ref_below;
 always @(posedge clk)
    if(reset_src) ref_below<=0;
    else if(en) ref_below<=ref_data<128;
 wire scope_trigger=(MULTI && mode>=5 && (demo || rate>=3)) ? (ref_below && ref_data>=128 && (tracking || bypass || demo)) : mode!=4 ? crossing :
                    demo ? dac_mark : (env_hit || (timeout_count>=16000 && crossing));
 reg [8:0] col;
 reg [12:0] sub;
 reg [7:0] low,high;
 wire [12:0] terminal=rate==0 ? 13'd0 : rate==1 ? 13'd24 : rate==2 ? 13'd99 :
                      rate==3 ? 13'd499 : rate==4 ? 13'd2499 : 13'd4999;
 wire [7:0] bottom=data<low?data:low;
 wire [7:0] top=data>high?data:high;
 reg [15:0] trace;
 // The two extra traces use the same bank, trigger, sample enable, and
 // min/max bucket boundaries as the DAC. Never trigger each row separately.
 wire [31:0] extra_trace;
 wire [7:0] frame_diff;
 wire [7:0] i_span,q_span;
 wire lag_valid,lag_neg;
 wire [14:0] phase100,time10;
 generate if(MULTI) begin : extra
    lag_meter meter(clk,reset_src || mode<5 || dc,en,ref_data,data,
                    lag_valid,lag_neg,phase100,time10);
    reg [31:0] memory[0:1023];
    reg [31:0] q;
    reg [7:0] ahi,alo,rhi,rlo;
    // Compare simultaneous codes before the min/max pixel reduction.
    wire [7:0] diff=data>ref_data ? data-ref_data : ref_data-data;
    reg [7:0] peak_diff,shown_diff;
    assign frame_diff=shown_diff;
    // Peak-to-peak codes over precisely the samples in this I/Q frame.
    // Only transfer the readouts when the displayed bank changes.
    reg [7:0] imin,imax,qmin,qmax,shown_i,shown_q;
    assign i_span=shown_i;
    assign q_span=shown_q;
    always @(posedge clk) begin
        if(restart) begin shown_i<=0; shown_q<=0; end
        else if(iq_mode && ready && frame && !hold) begin
            shown_i<=imax-imin; shown_q<=qmax-qmin;
        end
        if(iq_mode && en && !ready) begin
            if(!capturing || am_data<imin) imin<=am_data;
            if(!capturing || am_data>imax) imax<=am_data;
            if(!capturing || ref_data<qmin) qmin<=ref_data;
            if(!capturing || ref_data>qmax) qmax<=ref_data;
        end
    end
    always @(posedge clk) begin
        if(restart) begin peak_diff<=0; shown_diff<=0; end
        else if(ready) begin
            if(frame && !hold) shown_diff<=peak_diff;
        end else if(en && (!capturing || diff>peak_diff)) peak_diff<=diff;
    end
    wire [7:0] amx=am_data>ahi ? am_data:ahi;
    wire [7:0] amn=am_data<alo ? am_data:alo;
    wire [7:0] rmx=ref_data>rhi ? ref_data:rhi;
    wire [7:0] rmn=ref_data<rlo ? ref_data:rlo;
    always @(posedge clk) begin
        q<=memory[{bank,addr}];
        if(!restart && !ready && en) begin
            if(capturing && sub==terminal)
                memory[{!bank,col}]<={amx,amn,rmx,rmn};
            if(!capturing || sub==terminal) begin
                ahi<=am_data; alo<=am_data; rhi<=ref_data; rlo<=ref_data;
            end else begin
                ahi<=amx; alo<=amn; rhi<=rmx; rlo<=rmn;
            end
        end
    end
    assign extra_trace=q;
 end else begin : single_view
    assign i_span=0; assign q_span=0;
    assign lag_valid=0; assign lag_neg=0;
    assign phase100=0; assign time10=0;
    assign extra_trace=0;
    assign frame_diff=0;
 end
 endgenerate
 reg [7:0] view_lo,view_hi;
 reg [19:0] view_hz;
 reg [2:0] view_src;
 reg [2:0] view_rate;
 reg view_zoom,view_hold;
 reg view_valid,view_neg;
 reg [14:0] view_phase,view_time;
 always @(posedge clk) begin
    trace<=ram[{bank,addr}];
    if(rst) view_tone<=375;
    else if(frame) view_tone<=tone;
    if(frame) begin
        view_zoom<=zoom; view_hold<=hold;
        view_src<=src; view_rate<=rate;
    end
    if(restart) begin
        view_valid<=0; view_neg<=0; view_phase<=0; view_time<=0;
        ready<=0; visible<=0; capturing<=0; timeout_count<=0; bank<=0;
        view_lo<=128; view_hi<=128; view_hz<=0; view_lock<=0; view_track<=0;
    end else if(ready) begin
        if(frame && !hold) begin
            bank<=!bank; ready<=0; visible<=1; view_lock<=locked;
            view_valid<=lag_valid; view_neg<=lag_neg;
            view_phase<=phase100; view_time<=time10;
            view_lo<=vmin; view_hi<=vmax; view_track<=tracking;
            view_hz<=measured && pp>=8 ? hz:20'd0;
        end
    end else if(en) begin
        if(!capturing) begin
            if(scope_trigger || timeout_count>=trigger_limit || dc) begin
                capturing<=1; locked<=scope_trigger; timeout_count<=0;
                col<=0; sub<=0; low<=data; high<=data;
            end else timeout_count<=timeout_count+1'b1;
        end else if(sub==terminal) begin
            ram[{!bank,col}]<={top,bottom};
            low<=data; high<=data; sub<=0;
            if(col==399) begin capturing<=0; ready<=1; end
            else col<=col+1'b1;
        end else begin low<=bottom; high<=top; sub<=sub+1'b1; end
    end
 end
 wire [23:0] freq,a,b,c;
 wire view_iq=MULTI && (view_src==1 || view_src==2);
 decimal_digits f(clk,MULTI && demo && (view_src>=5 || view_iq) ? {10'd0,view_tone} : view_hz,freq);
 wire [7:0] metric=MULTI && view_src==6 ? frame_diff : view_hi-view_lo;
 decimal_digits p(clk,{12'd0,metric},a);
 // Reuse the two single-channel extrema converters during OVERLAY.
 decimal_digits l(clk,MULTI && view_src==6 ? {5'd0,view_phase} : {12'd0,view_iq ? i_span : view_lo},b);
 decimal_digits h(clk,MULTI && view_src==6 ? {5'd0,view_time} : {12'd0,view_iq ? q_span : view_hi},c);
 display #(.MULTI(MULTI)) lcd(clk,rst,demo,view_src,view_rate,view_zoom,view_hold,view_lock,
             visible,trace,freq,a[11:0],b[19:0],c[19:0],frame,addr,rgb,hs,vs,pclk,bl,de,
             extra_trace,view_tone,bypass,view_track,view_valid,view_neg);
endmodule

module decimal_digits(input wire clk,input wire [19:0] value,output reg [23:0] digits);
 reg [4:0] n=0;
 reg [43:0] shift;
 reg [43:0] adjusted;
 integer i;
 always @* begin
    adjusted=shift;
    for(i=20;i<44;i=i+4)
        if(shift[i+:4]>=5) adjusted[i+:4]=shift[i+:4]+4'd3;
 end
 always @(posedge clk)
    if(n==0) begin digits<=shift[43:20]; shift<={24'd0,value}; n<=20; end
    else begin shift<=adjusted<<1; n<=n-1'b1; end
endmodule
