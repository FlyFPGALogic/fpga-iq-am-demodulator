/* 2 MS/s: 60 kHz carrier, 1..750 Hz triangular AM, depth 80%.
   Each phase is stable for 25 system clocks. Register all math before capture. */
module am_source #(parameter ADC_MODEL=0)(input wire clk,rst,advance,output reg [7:0] code, output wire sync_mark,
                 input wire [9:0] tone,output wire [7:0] reference);
    reg [13:0] phase;
    reg [6:0] carrier;
    // The tracking demo models 3 ADC samples (9 carrier LUT steps).
    // Start at index 22 so the mixer sees index 13 (46.8 degrees).
    // Move the ADC-view trigger by four samples to keep carrier index 76.
    localparam [6:0] INITIAL_CARRIER=ADC_MODEL ? 7'd22 : 7'd10;
    localparam [13:0] SYNC_EPOCH=ADC_MODEL ? 14'd2218 : 14'd2222;
    reg [13:0] epoch;
    // Keep phase*125 + fraction modulo 2,000,000. Only the increment
    // changes on a drag. This also retains the original 375 Hz samples.
    reg [6:0] fraction;
    wire [9:0] total=tone+{3'd0,fraction};
    wire [2:0] step=total>=750 ? 3'd6 : total>=625 ? 3'd5 : total>=500 ? 3'd4 :
                    total>=375 ? 3'd3 : total>=250 ? 3'd2 : total>=125 ? 3'd1 : 3'd0;
    wire [9:0] remainder=total-step*10'd125;
    wire [13:0] next_phase=phase+{11'd0,step};
    // After tuning, the old 8 ms epoch no longer repeats. Trigger the
    // single ADC view on the next carrier rise near the upper ramp.
    reg tuned,wait_carrier;
    wire carrier_rise=carrier>=76 && carrier<=78;
    assign sync_mark = tuned ? wait_carrier && carrier_rise : epoch==SYNC_EPOCH;
    reg signed [15:0] lut[0:127], wave;
    initial $readmemh("rtl/cos.hex",lut);
    wire [13:0] ramp = phase<8000 ? phase : 14'd16000-phase;
    reg [21:0] scaled;
    reg signed [8:0] amplitude;
    // Actual quantized modulation before multiplication, scaled like DEMOD.
    assign reference={amplitude[6:0],1'b0}-8'd12;
    reg signed [24:0] product;
    wire signed [24:0] biased = product + 25'sd2105344; // 128.5 in Q14
    always @(posedge clk) begin
        if(rst) begin
            phase<=0; fraction<=0; carrier<=INITIAL_CARRIER; epoch<=0;
            tuned<=0; wait_carrier<=0;
        end
        else if(advance) begin
            fraction<=remainder[6:0];
            if(tone!=375) tuned<=1;
            if(phase<6600 && next_phase>=6600) wait_carrier<=1;
            else if(carrier_rise) wait_carrier<=0;
            phase<=next_phase>=16000 ? next_phase-14'd16000 : next_phase;
            epoch<=epoch==15999 ? 14'd0 : epoch+1'b1;
            carrier<=carrier>=97 ? carrier-7'd97 : carrier+7'd3;
        end
        wave<=lut[carrier];
        scaled<=ramp*9'd459+22'd16384;
        // 0 Hz is unmodulated carrier at the mean level. Freeze phase.
        amplitude<=tone==0 ? 9'd70 : 9'd14+{2'b00,scaled[21:15]};
        product<=amplitude*wave;
        code<=biased[21:14];
    end
endmodule
