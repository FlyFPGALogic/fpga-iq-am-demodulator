module controls #(parameter integer DEBOUNCE=500000, parameter MULTI=0)(
 input wire clk,rst, input wire [3:0] keys,
 input wire valid,input wire [3:0] contacts,input wire [9:0] tx,ty,
 output reg [2:0] mode, output reg [2:0] scale, output reg zoom,hold,
 input wire demo, output reg [9:0] tone,output reg bypass,output wire switch_input);
 reg [18:0] cnt[0:3];
 reg [3:0] stable,press;
 reg down,dragging;
 reg [2:0] other_scale;
 assign switch_input=MULTI && press[3];
 wire switch_pred=MULTI && press[2];
 integer i;
 always @(posedge clk) begin
    for(i=0;i<4;i=i+1) begin
        press[i]<=0;
        // The two toggle keys must first be stably released after reset.
        if(rst) begin stable[i]<=!(MULTI && i>=2); cnt[i]<=0; end
        else if(keys[i]==stable[i]) cnt[i]<=0;
        else if(cnt[i]==DEBOUNCE-1) begin
            stable[i]<=keys[i]; press[i]<=!keys[i]; cnt[i]<=0;
        end else cnt[i]<=cnt[i]+1'b1;
    end
 end
 wire hit=valid && !down && contacts==1 && tx<480;
 wire touch_pred=MULTI && mode>=5 && hit && ty<32 && tx>=160 && tx<320;
 wire tap=hit && ty>=224 && ty<272;
 // Capture only gestures that start in the slider. Keep following x
 // when the finger strays vertically, without firing other buttons.
 wire slider=MULTI && demo && mode>=5;
 wire grab=slider && hit && tx<400 && ty>=176 && ty<224;
 wire move=slider && dragging && valid && contacts==1 && tx<480;
 wire [9:0] drag_hz=tx<=12 ? 10'd0 : tx>=387 ? 10'd750 : (tx-10'd12)<<1;
 wire [9:0] fine_hz=tx<400 ? (tone==0 ? tone : tone-1'b1) :
                             (tone==750 ? tone : tone+1'b1);
 function automatic [2:0] timebase(input [9:0] hz);
    timebase=hz==0 || hz>=200 ? 3'd1 : hz>=50 ? 3'd2 :
             hz>=10 ? 3'd3 : hz>=2 ? 3'd4 : 3'd5;
 endfunction
 wire [2:0] choice=press[0]?3'd1:press[1]?3'd2:press[2]?3'd3:3'd4;
 wire [2:0] target=|press ? (mode==choice?3'd0:choice) :
                   (MULTI && (mode==1 || mode==2)) ? 3'd3 :
                   (mode==(MULTI?6:4)?3'd0:mode+3'd1);
 always @(posedge clk) begin
    if(rst) begin down<=0; dragging<=0; mode<=MULTI?3'd6:3'd0; scale<=1; other_scale<=1; zoom<=0; hold<=0; tone<=375; bypass<=0; end
    else begin
        // One shared switch for KEY3 and PRED, including coincident taps.
        if(switch_pred || touch_pred) bypass<=!bypass;
        if(valid) down<=contacts!=0;
        if(!slider || |press || (valid && contacts!=1)) dragging<=0;
        else if(grab) dragging<=1;
        if(switch_input) begin
            hold<=0; other_scale<=scale; scale<=other_scale;
        end else if(switch_pred || touch_pred) begin
            hold<=0;
        end else if(|press || (tap && tx<120)) begin
            mode<=target;
            // KEY1/KEY2 select the DAC tap within one shared I/Q page.
            if(!(MULTI && (mode==1 || mode==2) && (target==1 || target==2))) begin
                hold<=0; zoom<=0;
                scale<=!MULTI && target==4 ? 3'd0 : MULTI && demo ? timebase(tone) : 3'd1;
            end
        end else if(grab || move) begin
            tone<=drag_hz; scale<=timebase(drag_hz); hold<=0;
        end else if(MULTI && hit && ty<32) begin
            if(mode<5) begin mode<=5; scale<=demo ? timebase(tone) : 3'd1; zoom<=0; hold<=0; end
            else if(tx<160) mode<=mode==5 ? 3'd6 : 3'd5;
            else if(tx>=320 && demo) begin
                tone<=fine_hz; scale<=timebase(fine_hz);
                hold<=0;
            end
        end else if(tap) begin
            if(tx<240) begin scale<=scale==(MULTI ? 5 : 2) ? 3'd0 : scale+3'd1; hold<=0; end
            else if(tx<360) zoom<=!zoom;
            else hold<=!hold;
        end
    end
 end
endmodule
