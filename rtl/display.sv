module display #(parameter MULTI=0)(input wire clk,rst,demo,input wire [2:0] mode,input wire [2:0] scale,
 input wire zoom,hold,locked,visible,input wire [15:0] trace,
 input wire [23:0] freq,input wire [11:0] pp,input wire [19:0] lo,hi,
 output wire frame,output wire [8:0] addr,output reg [15:0] rgb,
 output reg hs,vs,pclk,output wire bl,output reg de,
 input wire [31:0] extra_trace,input wire [9:0] tone,input wire bypass,tracking,
 input wire lag_valid,lag_neg);
 // 50 MHz / 6, change RGB on falling edge. 525 x 286 total.
 reg [2:0] phase;
 reg [9:0] h;
 reg [8:0] v;
 wire active=h>=43 && h<523 && v>=12 && v<284;
 wire [8:0] x=h[8:0]-9'd43;
 wire [8:0] y=v-9'd12;
 assign addr=x;
 assign frame=h==0 && v==0 && phase==0;
 assign bl=!rst;
 localparam [15:0] NAVY=16'h08e4,PANEL=16'h1166,MINT=16'h36fa,
   GOLD=16'hfe69,WHITE=16'hefdf,FAINT=16'h8d17,GRID=16'h19c8;
 reg [7:0] font[0:2047];
 initial $readmemh("rtl/font.hex",font);
 function automatic [23:0] number(input [11:0] d);
    number={4'h3,d[11:8],4'h3,d[7:4],4'h3,d[3:0]};
 endfunction
 // Signed five-digit magnitude. Suppress leading zeros and negative zero.
 function automatic [79:0] reading(input [19:0] d,input neg,input hundredths);
    reg [7:0] s,u,w,m,p,q;
    begin
        s=d==0 ? " " : neg ? "-" : "+";
        u={4'h3,d[19:16]}; w={4'h3,d[15:12]}; m={4'h3,d[11:8]};
        p={4'h3,d[7:4]}; q={4'h3,d[3:0]};
        if(d[19:16]==0) begin u=s; s=" "; end
        if(d[19:12]==0) begin w=u; u=" "; end
        if(!hundredths && d[19:8]==0) begin m=w; w=" "; end
        reading=hundredths ? {" ",s,u,w,m,".",p,q,"  "} : {" ",s,u,w,m,p,".",q,"  "};
    end
 endfunction
 wire [47:0] hz=freq==0?"------":{number(freq[23:12]),number(freq[11:0])};
 wire [39:0] channel=mode==1?"I    ":mode==2?"Q    ":mode==3?"ENV  ":mode==4?"ADC  ":"DEMOD";
 wire [39:0] speed=scale==0?" 20US":scale==1?"500US":scale==2?"  2MS":
                   scale==3?" 10MS":scale==4?" 50MS":"100MS";
 reg [79:0] label_text;
 reg [15:0] ink,bg;
 reg [2:0] block_id;
 reg [3:0] pos;
 reg [7:0] code,glyph;
 reg [15:0] pixel;
 reg [8:0] upper,lower;
 wire [10:0] a={3'b0,trace[15:8]}*3'd5;
 wire [10:0] b={3'b0,trace[7:0]}*3'd5;
 // The screen centre is code 128. Unsigned underflow above the top
 // is clamped to zero so a segment spanning the viewport stays visible.
 function automatic [8:0] row(input [10:0] val,input z);
    row=z ? (val>1088?9'd0:9'd272-val[10:2]) : 9'd192-{1'b0,val[10:3]};
 endfunction
 reg [5:0] gx,gy;
 wire trio=MULTI && mode==5;
 wire overlay=MULTI && mode==6;
 wire comparison=trio || overlay;
 wire iq=MULTI && (mode==1 || mode==2);
 wire [8:0] plot_y=y-9'd32;
 wire q_lane=y>=128;
 wire [6:0] iq_y=q_lane ? y[6:0] : plot_y[6:0];
 wire [15:0] iq_trace=q_lane ? extra_trace[15:0] : extra_trace[31:16];
 // Same signed scale in both lanes. Code 128 is the zero line.
 // Keep the endpoints outside the viewport when zoomed to avoid false rails.
 function automatic [8:0] iq_row(input [7:0] val,input z);
     reg [9:0] scaled;
     begin
         scaled=val*3'd3;
         iq_row=z ? 9'd240-{1'b0,scaled[9:2]} : 9'd192-{2'b0,scaled[9:3]};
     end
 endfunction
 reg [8:0] iq_top,iq_bot;
 wire [8:0] iq_pos=9'd96+{2'b0,iq_y};
 // DEMO reserves 48 rows for the slider. EXT keeps the full plot.
 wire [1:0] lane=demo ? (plot_y<48 ? 2'd0 : plot_y<96 ? 2'd1 : 2'd2) : plot_y[7:6];
 wire [5:0] lane_y=plot_y[5:0]-(demo ? (lane==0 ? 6'd0 : lane==1 ? 6'd48 : 6'd32) : 6'd0);
 localparam [15:0] SKY=16'h655f;
 wire [15:0] lane_color=lane==0?GOLD:lane==1?SKY:MINT;
 wire [15:0] selected=lane==0?extra_trace[31:16]:lane==1?extra_trace[15:0]:trace;
 wire [23:0] set_hz=number(freq[11:0]);
 wire [8:0] knob=tone[9:1]+9'd12;
 wire dc=demo && tone==0;
 wire [8:0] distance=x>=knob ? x-knob : knob-x;
 function automatic [5:0] small_row(input [7:0] val,input z,compact_plot);
     reg [5:0] r;
     reg [7:0] reduced;
     begin
         r=!z ? ~val[7:2] : val<64 ? 6'd63 : val>191 ? 6'd0 : 6'd31-val[6:1];
         reduced=r*2'd3;
         small_row=compact_plot ? reduced[7:2] : r;
     end
 endfunction
 reg [5:0] lane_top,lane_bot;
 // Both traces use the same viewport, centred on code 128.
 // Preserve off-screen bounds at x2 so clipped segments do not draw rails.
 function automatic [8:0] overlay_row(input [7:0] val,input z,compact_plot);
     reg [9:0] scaled;
     reg [11:0] reduced;
     begin
         scaled=val*3'd3;
         reduced=val*4'd9;
         if(compact_plot)
             overlay_row=z ? (reduced>=1976 ? 9'd0 : 9'd247-reduced[11:3])
                           : 9'd175-{1'b0,reduced[11:4]};
         else overlay_row=z ? (scaled>=640 ? 9'd0 : 9'd319-scaled[9:1])
                            : 9'd223-{1'b0,scaled[9:2]};
     end
 endfunction
 reg [8:0] ref_top,ref_bot,out_top,out_bot;
 wire ref_hit=y>=ref_top && y<=ref_bot;
 wire out_hit=y>=out_top && y<=out_bot;
 always @(posedge clk) begin
    iq_top<=iq_row(iq_trace[15:8],zoom);
    iq_bot<=iq_row(iq_trace[7:0],zoom);
    ref_top<=overlay_row(extra_trace[15:8],zoom,demo);
    ref_bot<=overlay_row(extra_trace[7:0],zoom,demo);
    out_top<=overlay_row(trace[15:8],zoom,demo);
    out_bot<=overlay_row(trace[7:0],zoom,demo);
    lane_top<=small_row(selected[15:8],zoom,demo);
    lane_bot<=small_row(selected[7:0],zoom,demo);
 end
 always @(posedge clk) begin
    if(rst) begin gx<=0; gy<=0; end
    else if(phase==5) begin
        gx<=h==42 || gx==39 ? 6'd0:gx+6'd1;
        if(h==524) gy<=v==43 || gy==39 ? 6'd0:gy+6'd1;
    end
 end
 always @* begin
    block_id=x<80?3'd0:x<160?3'd1:x<240?3'd2:x<320?3'd3:x<400?3'd4:3'd5;
    pos=x[6:3]-block_id*4'd10;
    bg=PANEL; ink=WHITE; label_text="          ";
    if(iq && y<32) begin
        if(y>=8 && y<24) case(block_id)
            0: begin label_text=demo?" DEMO AM  ":" EXT ADC  "; ink=demo?GOLD:MINT; end
            1: label_text={"DAC ",channel," "};
            2: begin label_text=hold?"   HOLD   ":"  I + Q   "; ink=hold?GOLD:WHITE; end
            3: label_text={speed,"/DIV "};
            4: label_text=demo?{"  ",set_hz," HZ  "}:{hz," HZ "};
            default: begin label_text="  TRIO +  "; ink=FAINT; end
        endcase
    end else if(iq && y<224) begin
        if(x<400) begin
            bg=NAVY;
            if(gx==0 || iq_y==24 || iq_y==72) bg=GRID;
            if(iq_y==48 || x==200) bg=16'h332d;
            if(iq_y==0) bg=PANEL;
            if(visible && iq_pos>=iq_top && iq_pos<=iq_bot) bg=q_lane ? MINT : GOLD;
        end else begin
            if(iq_y==0) bg=NAVY;
            case(iq_y[6:4])
                1: begin label_text=q_lane?"   Q BB   ":"   I BB   "; ink=q_lane ? MINT : GOLD; end
                2: begin label_text=" P-P CODE "; ink=FAINT; end
                3: label_text=visible?{"    ",number(q_lane ? hi[11:0] : lo[11:0]),"   "}:"   ---    ";
                4: begin
                    label_text=q_lane ? (zoom?"    X2    ":"    X1    ") :
                                       (locked?" ENV SYNC ":"   AUTO   ");
                    ink=FAINT;
                end
                5: if(q_lane) begin
                    label_text=bypass?" PRED OFF ":" PRED ON  "; ink=bypass ? GOLD : MINT;
                end
                default: label_text="          ";
            endcase
        end
    end else if(comparison && y<32) begin
        if(x>=160 && x<320) bg=bypass?16'h9224:16'h024a;
        if(x>=320 && demo) bg=16'h038e;
        if(x==159 || x==319 || y==31) bg=NAVY;
        if(y>=8 && y<24) case(block_id)
            0: begin label_text=demo?" DEMO AM  ":" EXT ADC  "; ink=demo?GOLD:MINT; end
            1: begin label_text=hold?"   HOLD   ":overlay?" OVERLAY  ":"   TRIO   "; ink=hold?GOLD:WHITE; end
            2: label_text="     PRED ";
            3: label_text=bypass?" OFF      ":" ON       ";
            4: label_text=demo?{"  -    ",set_hz}:{"    ",hz};
            default: label_text=demo?" HZ    +  ":" HZ       ";
        endcase
    end else if(comparison && demo && x<400 && y>=176 && y<224) begin
        if(y<192) begin
            ink=FAINT;
            case(block_id)
                0: label_text=" 0 HZ     ";
                2: begin label_text="  375 HZ  "; ink=GOLD; end
                4: label_text="   750 HZ ";
                default: label_text="          ";
            endcase
        end else begin
            if((x==12 || x==137 || x==199 || x==262 || x==387) && y>=200 && y<=214) bg=FAINT;
            if(x>=12 && x<=387 && y>=203 && y<=207) bg=x<=knob ? GOLD : FAINT;
            if(distance<=7 && y>=195 && y<=215) bg=GOLD;
            if(distance<=1 && y>=199 && y<=211) bg=NAVY;
        end
    end else if(overlay && y<224) begin
        if(x<400) begin
            bg=NAVY;
            if(gx==0 || (demo ? (plot_y==24 || plot_y==48 || plot_y==96 || plot_y==120) : plot_y[4:0]==0)) bg=GRID;
            if(y==(demo ? 103 : 127) || x==200) bg=16'h332d;
            if(visible && (ref_hit || out_hit))
                bg=ref_hit && out_hit ? WHITE : ref_hit ? GOLD : MINT;
        end else begin
            ink=FAINT;
            case(plot_y[7:4])
                0: begin label_text=demo?" MOD REF  ":" PRE COMP "; ink=GOLD; end
                1: begin label_text="  DEMOD   "; ink=MINT; end
                2: begin label_text=" OVERLAP  "; ink=WHITE; end
                3: label_text="PHASE DEG ";
                4: begin label_text=lag_valid && !dc ? reading(lo,lag_neg,1'b1):"   ---    "; ink=WHITE; end
                5: label_text=" DELAY US ";
                6: begin label_text=lag_valid && !dc ? reading(hi,lag_neg,1'b0):"   ---    "; ink=WHITE; end
                7: label_text=" MAX DIFF ";
                8: begin label_text=visible?{" ",number(pp)," CODES"}:"   ---    "; ink=WHITE; end
                9: label_text={speed,"/DIV "};
                10: label_text=zoom?"    X2    ":"    X1    ";
                11: begin
                    label_text=dc?"    DC    ":bypass?"  BYPASS  ":tracking?"  TRACK   ":"  FAST    ";
                    ink=tracking && !bypass ? MINT : GOLD;
                end
                default: label_text="          ";
            endcase
        end
    end else if(trio && y<224) begin
        if(x<400) begin
            bg=NAVY;
            if(gx==0 || (demo ? (lane_y==12 || lane_y==36) : lane_y[3:0]==0)) bg=GRID;
            if(lane_y==(demo ? 24 : 32) || x==200) bg=16'h332d;
            if(lane_y==0) bg=PANEL;
            if(visible && lane_y>=lane_top && lane_y<=lane_bot) bg=lane_color;
        end else if(demo && y>=176) begin
            if(y<192) label_text=" STEP HZ  ";
            else if(y<208) begin label_text="    1     "; ink=GOLD; end
        end else begin
            if(lane_y==0) bg=NAVY;
            if(lane_y[5:4]==1) begin
                ink=lane_color;
                label_text=lane==0?"  AM IN   ":lane==1?(demo?" MOD REF  ":" PRE COMP "):"  DEMOD   ";
            end else if(lane_y[5:4]==2) begin
                ink=FAINT;
                case(lane)
                    0: label_text={speed,"/DIV "};
                    1: label_text=zoom?"  X2      ":"  X1      ";
                    default: begin
                        label_text=dc?"    DC    ":bypass?"  BYPASS  ":tracking?"  TRACK   ":"  FAST    ";
                        ink=tracking && !bypass ? MINT : GOLD;
                    end
                endcase
            end
        end
    end else if(y<32) begin
        if(y>=8 && y<24) case(block_id)
            0: begin label_text=demo?" DEMO AM  ":" EXT ADC  "; ink=demo?GOLD:MINT; end
            1: label_text={"DAC ",channel," "};
            2: begin label_text=hold?"  HOLD    ":"  RUN     "; ink=hold?GOLD:MINT; end
            3: label_text=locked?((demo && mode==4)?" AM SYNC  ":" RISE +   "):" AUTO     ";
            4: if(MULTI) begin
                label_text=bypass?" PRED OFF ":" PRED ON  "; ink=bypass ? GOLD : MINT;
            end else label_text=" 2 MS/S   ";
            default: begin label_text=MULTI?"  TRIO +  ":" 8 BIT    "; ink=FAINT; end
        endcase
    end else if(y<192) begin
        if(x<400) begin
            bg=NAVY;
            if(gx==0 || gy==0) bg=GRID;
            if(y==112 || x==200) bg=16'h332d;
            if((y>=110 && y<=114 && gx[2:0]==0) ||
               (x>=198 && x<=202 && gy[2:0]==0)) bg=FAINT;
            if(visible && y+1'b1>=upper && y<=lower+1'b1) bg=MINT;
        end else begin
            ink=FAINT;
            case(y[7:4])
                2: label_text=" FREQ  HZ ";
                3: begin label_text={"  ",hz,"  "}; ink=WHITE; end
                5: label_text=" P-P CODE ";
                6: begin label_text={"    ",number(pp),"   "}; ink=GOLD; end
                8: begin label_text={" HI  ",number(hi[11:0]),"  "}; ink=WHITE; end
                9: begin label_text={" LO  ",number(lo[11:0]),"  "}; ink=WHITE; end
                11: begin label_text=(hi==12'h255 || lo==0)?"   RAIL   ":"          "; ink=GOLD; end
                default: label_text="          ";
            endcase
        end
    end else if(y<224) begin
        bg=NAVY; ink=FAINT;
        if(y>=200 && y<216) case(block_id)
            0: label_text=" TIME/DIV ";
            1: begin label_text={speed,"     "}; ink=WHITE; end
            2: label_text=" CODE/DIV ";
            3: begin label_text=zoom?" 32       ":" 64       "; ink=WHITE; end
            4: label_text=" CENTER   ";
            default: label_text=" 128      ";
        endcase
    end else begin
        if(x<120) begin bg=16'h038e; label_text="   SOURCE "; end
        else if(x<240) label_text="   TIME   ";
        else if(x<360) label_text="   GAIN   ";
        else begin bg=hold?16'h9b23:16'h024a; label_text=hold?"   RUN    ":"   HOLD   "; end
        pos=x[6:3]-(x<120?4'd2:x<240?4'd1:x<360?4'd0:4'd15);
        if(y<240 || y>=256 || pos>=10) label_text="          ";
        if(x==119 || x==239 || x==359 || y==224) bg=NAVY;
    end
 end
 always @(posedge clk) begin
    upper<=row(a,zoom); lower<=row(b,zoom);
    code<=pos<10 ? label_text[(9-pos)*8+:8] : 8'h20;
    glyph<=font[{code[6:0],y[3:0] ^ ((y<32 || (!comparison && !iq && y>=192 && y<224))?4'h8:4'h0)}];
    pixel<=glyph[7-x[2:0]]?ink:bg;
    if(rst) begin
        phase<=0; h<=0; v<=0; pclk<=0; de<=0; hs<=0; vs<=0; rgb<=0;
    end else begin
        phase<=phase==5?3'd0:phase+3'd1;
        if(phase==2) pclk<=1;
        if(phase==5) begin
            pclk<=0; hs<=h<41; vs<=v<10; de<=active; rgb<=active?pixel:16'd0;
            h<=h==524?10'd0:h+10'd1;
            if(h==524) v<=v==285?9'd0:v+9'd1;
        end
    end
 end
endmodule
