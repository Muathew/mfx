// -----------------------------------------------------------------------------
// aud_clipper : pre-gain + hard clipper, one-clock AXIS register slice
//
//     v = clamp( u * 2^drive,  -CLIP_THRESHOLD, +CLIP_THRESHOLD )
//
// Runs on the 384 kHz stream inside the oversampled distortion, so the harmonics it creates up
// to 192 kHz are removed by the decimation filter instead of folding back into the audio band.
// drive = 0..3 gives x1 / x2 / x4 / x8 and must be synchronous to clk. TLAST/TID/side fields
// pass through. Model: matlab/model/pm_clipper.m
// -----------------------------------------------------------------------------
module aud_clipper
    import aud_pkg::*;
(
    input  logic        clk,
    input  logic        nreset,
    input  logic [1:0]  drive,

    input  logic [31:0] s_axis_tdata,
    input  logic [2:0]  s_axis_tid,
    input  logic        s_axis_tlast,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,

    output logic [31:0] m_axis_tdata,
    output logic [2:0]  m_axis_tid,
    output logic        m_axis_tlast,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready
);

    localparam logic signed [SAMPLE_W+2:0] THRESHOLD = aud_coeffs_pkg::CLIP_THRESHOLD;

    logic signed [SAMPLE_W+2:0] driven;     // 3 extra bits: x8 cannot wrap
    sample_t                    clipped;

    assign driven = (SAMPLE_W+3)'(get_sample(s_axis_tdata)) <<< drive;

    always_comb begin
        if (driven > THRESHOLD)       clipped = sample_t'(THRESHOLD);
        else if (driven < -THRESHOLD) clipped = sample_t'(-THRESHOLD);
        else                          clipped = sample_t'(driven);
    end

    assign s_axis_tready = !m_axis_tvalid || m_axis_tready;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            m_axis_tvalid <= 1'b0;
        end else if (s_axis_tvalid && s_axis_tready) begin
            m_axis_tvalid <= 1'b1;
        end else if (m_axis_tready) begin
            m_axis_tvalid <= 1'b0;
        end
    end

    always_ff @(posedge clk) begin
        if (s_axis_tvalid && s_axis_tready) begin
            m_axis_tdata <= set_sample(s_axis_tdata, clipped);
            m_axis_tid   <= s_axis_tid;
            m_axis_tlast <= s_axis_tlast;
        end
    end

endmodule
