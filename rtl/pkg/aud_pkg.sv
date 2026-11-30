// -----------------------------------------------------------------------------
// aud_pkg : shared definitions for the audio blocks between the I2S RX and TX IPs
//
// Every block in rtl/ passes audio as AXI4-Stream beats in the format of the Xilinx I2S IPs:
//   TDATA[31:28] metadata  (passed through)
//   TDATA[27:4]  24-bit signed sample
//   TDATA[3:0]   preamble  (passed through)
//   TID[2:0]     channel id, 0 = left, 1 = right. Blocks with state keep one state per channel.
// One beat carries one sample of one channel. A block changes the sample and keeps the rest,
// so metadata, preamble and TID always arrive at the transmitter unchanged.
//
// The arithmetic helpers below are mirrored by matlab/model (pm_round_sat, pm_sat), which is
// what makes the MATLAB model bit-exact.
// -----------------------------------------------------------------------------
package aud_pkg;

    localparam int SAMPLE_W = 24;
    typedef logic signed [SAMPLE_W-1:0] sample_t;

    localparam sample_t SAMPLE_MAX = {1'b0, {(SAMPLE_W-1){1'b1}}};
    localparam sample_t SAMPLE_MIN = {1'b1, {(SAMPLE_W-1){1'b0}}};

    function automatic sample_t get_sample(input logic [31:0] tdata);
        return sample_t'(tdata[27:4]);
    endfunction

    function automatic logic [31:0] set_sample(input logic [31:0] tdata, input sample_t s);
        return {tdata[31:28], s, tdata[3:0]};
    endfunction

    // Round half up and arithmetic shift right: floor((acc + 2^(shift-1)) / 2^shift)
    function automatic logic signed [63:0] rshift_round(input logic signed [63:0] acc, input int shift);
        if (shift <= 0) return acc;
        return (acc + (64'sd1 <<< (shift - 1))) >>> shift;
    endfunction

    // Saturate to the range of a w-bit two's complement number
    function automatic logic signed [63:0] sat_w(input logic signed [63:0] v, input int w);
        logic signed [63:0] hi, lo;
        hi = (64'sd1 <<< (w - 1)) - 64'sd1;
        lo = -(64'sd1 <<< (w - 1));
        if (v > hi) return hi;
        if (v < lo) return lo;
        return v;
    endfunction

    // rshift_round + saturation to a sample
    function automatic sample_t round_sat(input logic signed [63:0] acc, input int shift);
        return sample_t'(sat_w(rshift_round(acc, shift), SAMPLE_W));
    endfunction

endpackage
