// Symmetric triangle, nominal 1..750 Hz at 50 kS/s. No fixed period tap.
// Work on the envelope so a non-integer number of cycles in the old 8 ms
// DC removal window cannot modulate the estimate. All amplitudes in Q8.
module tri_tracker(
    input wire clk,rst,en,dac_write,
    input wire [16:0] env,
    input wire signed [17:0] fallback,
    output wire signed [17:0] baseband,predicted,
    output wire tracking
);
    reg signed [17:0] h[0:28];
    reg [5:0] fill;
    reg [7:0] tick;
    integer i;
    always @(posedge clk) begin
        tick<=rst ? 8'd0 : {tick[6:0],en};
        if(rst) fill<=0;
        else if(en) begin
            if(fill<29) fill<=fill+1'b1;
            h[0]<={1'b0,env};
            for(i=1;i<=28;i=i+1) h[i]<=h[i-1];
        end
    end
    // A turn at h[14] is already visible on both sides. Recover its height
    // from the straight portions at +/-6 and +/-14 samples, away from the
    // rounded tip. Their average cancels fractional sample timing error.
    reg signed [19:0] inner,outer;
    reg signed [21:0] curvature;
    reg signed [19:0] vertex;
    reg maximum,minimum;
    always @(posedge clk) begin
        inner<=h[8]+h[20]; outer<=h[0]+h[28];
        curvature<=(inner-outer)*3'sd3;
        vertex<=(inner>>>1)+$signed(curvature[21:3]);
        maximum<=h[14]>=h[13] && h[14]>h[15] && h[14]>h[8] && h[14]>h[20];
        minimum<=h[14]<=h[13] && h[14]<h[15] && h[14]<h[8] && h[14]<h[20];
    end
    reg signed [19:0] high,low;
    reg falling,seen;
    reg [1:0] good;
    reg [14:0] age,deadline;
    reg signed [17:0] extreme;
    reg signed [19:0] candidate;
    wire signed [20:0] span=high-low;
    wire signed [20:0] sum=high+low;
    wire signed [20:0] centre=sum>>>1;
    // A slow, quantized ramp can spend hundreds of samples at a single
    // level. Confirm a turn only after backing away by 1.5 input codes.
    // Retain the interpolated tip for steep ramps, the extremum for flats.
    wire signed [18:0] retreat=falling ? h[14]-extreme : extreme-h[14];
    wire signed [19:0] tip=(!falling && maximum) || (falling && minimum) ?
                          vertex : {{2{h[14][17]}},h[14]};
    wire plausible=age>=27 && age<=28500;
    wire [15:0] next_limit={age,1'b0}+16'd64;
    always @(posedge clk) begin
        if(rst) begin
            high<=0; low<=0; good<=0; age<=0; falling<=0; seen<=0;
            extreme<=0; candidate<=0; deadline<=28500;
        end else if(tick[4] && fill==29) begin
            if(retreat>=384) begin
                if(falling) low<=candidate; else high<=candidate;
                if(seen && plausible) begin
                    if(good<3) good<=good+1'b1;
                    deadline<=next_limit>=28500 ? 15'd28500 : next_limit[14:0];
                end else good<=0;
                falling<=!falling; seen<=1; age<=0;
                extreme<=h[14]; candidate<=h[14];
            end else begin
                if(retreat<0) begin extreme<=h[14]; candidate<=tip; end
                if(age>=deadline) begin
                    age<=0; seen<=0; good<=0; deadline<=28500;
                end else age<=age+1'b1;
            end
        end
    end

    // On a ramp the change over the last eight samples gives the slope.
    // If that interval straddles a turn, use an earlier straight line and
    // fold it at the measured vertex. 20 samples fit inside a half-cycle.
    reg signed [18:0] recent,prior;
    reg signed [19:0] ar,ap;
    reg signed [20:0] projected,edge_now,edge_old;
    reg use_old;
    reg signed [20:0] start_value,twice_limit;
    reg signed [18:0] slope8;
    reg signed [20:0] delta;
    reg valid_shape;
    always @(posedge clk) begin
        recent<=h[0]-h[8]; prior<=h[12]-h[20];
        ar<=recent<0 ? -recent : recent;
        ap<=prior<0 ? -prior : prior;
        projected<=h[12]+prior+(prior>>>1);
        edge_now<=recent>=0 ? high+high : low+low;
        edge_old<=prior>=0 ? high+high : low+low;
        // On shallow ramps a one-code step must not select an unusually
        // steep earlier segment. Only use it for a clear change in slope.
        use_old<=ap>ar+(ap>>>5) && (deadline<360 || ap>ar+512);
        start_value<=use_old ? projected : h[0];
        twice_limit<=use_old ? edge_old : edge_now;
        slope8<=use_old ? prior : recent;
        delta<=h[0]-h[1];
        valid_shape<=span>=2048 && span<=32768 &&
                     delta<(span>>>4)+256 && delta> -(span>>>4)-256 &&
                     h[0]<high+512 && h[0]>low-512;
    end
    // DAC hold midpoints from 74 to 93.5 us after the effective input.
    // 3.7 baseband samples in Q12, plus 1/40 sample per DAC clock.
    reg [14:0] lead;
    reg signed [34:0] product;
    reg signed [21:0] line_val,folded,recovered,raw;
    reg signed [22:0] correction;
    always @(posedge clk) begin
        if(rst || en) lead<=15'd15155;
        else if(dac_write && lead<19500) lead<=lead+15'd102;
        product<=slope8*$signed({1'b0,lead});
        line_val<=start_value+$signed(product[34:15]);
        folded<=((slope8>=0 && (line_val<<<1)>twice_limit) ||
                 (slope8<0 && (line_val<<<1)<twice_limit)) ?
                twice_limit-line_val : line_val;
        recovered<=folded-centre;
        raw<=h[0]-centre;
        correction<=folded-h[0];
    end
    wire ready=good>=2 && valid_shape;
    assign tracking=ready && correction<9216 && correction> -9216;
    assign baseband=ready ? raw[17:0] : fallback;
    assign predicted=tracking ? recovered[17:0] : baseband;
endmodule
