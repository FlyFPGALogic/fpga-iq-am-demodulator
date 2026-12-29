// 50 kS/s in, 2 MS/s out. All signals are signed Q8 ADC codes.
// For a 375 Hz triangle x(t+T/2) = -x(t). Predict only the increment:
// x(now) + x(now-T/2) - x(now-T/2+lead). The live sample stays in the path.
module triangle_lead(
    input wire clk,rst,en,dac_write,
    input wire signed [17:0] x,
    output wire signed [17:0] result
);
    // Before en, h[d] is x[k-d]. No uninitialized tap reaches the DAC.
    reg signed [17:0] h[1:88];
    reg [6:0] filled;
    integer i;
    always @(posedge clk) begin
        if (rst) filled<=0;
        else if (en) begin
            if (filled<88) filled<=filled+1'b1;
            h[1]<=x;
            for(i=2;i<=88;i=i+1) h[i]<=h[i-1];
        end
    end

    // T/2 = 66 + 2/3 samples. Precompute from stable history between en pulses.
    reg signed [18:0] delta;
    reg signed [26:0] third;
    reg signed [19:0] half_wave;
    // Around a turn, fit both straight sides outside the rounded region.
    // Relative to h[63] use the points at -25,-9 and +9,+25 samples.
    // Average the opposite slopes over their combined 32-sample span.
    reg signed [18:0] rise,fall;
    reg signed [19:0] span,imbalance,bend;
    reg signed [20:0] intercept_l,intercept_r;
    reg use_turn;
    wire signed [19:0] rate = span>>>5;
    wire signed [19:0] tolerance = (span<0 ? -span : span)>>>3;
    always @(posedge clk) begin
        delta<=h[66]-h[67];
        third<=delta*8'sd85;
        half_wave<=h[67]+$signed(third[26:8]);
        rise<=h[72]-h[88];
        fall<=h[54]-h[38];
        span<=rise+fall;
        imbalance<=rise-fall;
        bend<=(h[63]-h[72])+(h[63]-h[54]);
        intercept_l<=h[72]+rate*5'sd9;
        intercept_r<=h[54]+rate*5'sd9;
        use_turn<= (imbalance<tolerance && imbalance> -tolerance) &&
                   ((span>1024 && bend>(span>>>2)) ||
                    (span< -1024 && bend<(span>>>2)));
    end

    // At the first DAC hold midpoint the live sample is 74 us old.
    // 63 - (66+2/3) + 74/20 = 1/30. Increment by 1/40 per DAC write.
    // Approximate both fractions in Q13. Keep arithmetic off the pin path.
    reg [13:0] fraction;
    reg signed [21:0] base,other,slope;
    reg turn,crest;
    reg signed [36:0] product;
    reg signed [22:0] adj_l,adj_r,adjustment,estimate;
    wire signed [20:0] mismatch = x+half_wave;
    reg [3:0] match_count;
    reg locked;
    always @(posedge clk) begin
        if (rst) begin
            fraction<=0; match_count<=0; locked<=0; base<=0; slope<=0;
            turn<=0; crest<=0; other<=0;
        end else if (en) begin
            fraction<=14'd273;
            turn<=use_turn;
            crest<=span>0;
            base<=use_turn ? half_wave-intercept_l : half_wave-h[63];
            other<=half_wave-intercept_r;
            slope<=use_turn ? -rate : h[63]-h[62];
            // Require eight consecutive matches within 1.5 ADC codes.
            // Revert on the very first mismatch, including a level step.
            if (filled<88 || mismatch>384 || mismatch< -384) begin
                match_count<=0; locked<=0;
            end else if (match_count<7) match_count<=match_count+1'b1;
            else locked<=1;
        end else if (dac_write && fraction<8192) fraction<=fraction+14'd205;
        product<=slope*$signed({1'b0,fraction});
        adj_l<=base+$signed(product[35:13]);
        adj_r<=other-$signed(product[35:13]);
        // A historical crest is the lower of its two extended lines.
        // Subtraction from half_wave reverses that choice.
        adjustment<=turn && (crest ? adj_r>adj_l : adj_r<adj_l) ? adj_r : adj_l;
        estimate<=x+adjustment;
    end
    // Limit any unexpected correction to +/- 12 ADC codes. Fall back to
    // the fast channel for an invalid prediction instead of wrapping.
    wire safe = (adjustment>=-3072 && adjustment<=3072 &&
                 estimate>=-131072 && estimate<=131071);
    assign result = locked && safe ? estimate[17:0] : x;
endmodule
