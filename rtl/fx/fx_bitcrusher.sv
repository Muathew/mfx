// -----------------------------------------------------------------------------
// aud_fx_bitcrusher : bitcrusher pedal with output clean-up filters
//
//   s_axis -> [ bitcrusher ] -> [ dc_blocker ] -> [ biquad 19 kHz LPF ] -> m_axis
//                 \______________ aud_fx_bypass ______________/
//
// The DC blocker removes the offset that truncation (rounding towards -inf) adds; the
// low-pass takes the edge off the staircase above 19 kHz. The audible crush (bit depth,
// downsampling aliases below 19 kHz) is kept.
// depth_sel / rate_sel are aud_bitcrusher select codes. Bypassed = bit-exact, state zeroed.
// Model: matlab/model/pm_chain.m (bitcrusher part)
// -----------------------------------------------------------------------------
module aud_fx_bitcrusher #(
    parameter int NUM_CH = 2
)(
    input  logic        clk,
    input  logic        nreset,
    input  logic        enable,
    input  logic [2:0]  depth_sel,
    input  logic [2:0]  rate_sel,

    input  logic [31:0] s_axis_tdata,
    input  logic [2:0]  s_axis_tid,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,

    output logic [31:0] m_axis_tdata,
    output logic [2:0]  m_axis_tid,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready
);

    logic        active, clear;

    logic [31:0] in_tdata,  crush_tdata,  dc_tdata,  out_tdata;
    logic [2:0]  in_tid,    crush_tid,    dc_tid,    out_tid;
    logic        in_tvalid, crush_tvalid, dc_tvalid, out_tvalid;
    logic        in_tready, crush_tready, dc_tready, out_tready;

    aud_fx_bypass u_bypass (
        .clk              (clk),
        .nreset           (nreset),
        .enable           (enable),
        .active           (active),
        .clear_fx         (clear),
        .s_axis_tdata     (s_axis_tdata),
        .s_axis_tid       (s_axis_tid),
        .s_axis_tvalid    (s_axis_tvalid),
        .s_axis_tready    (s_axis_tready),
        .m_axis_tdata     (m_axis_tdata),
        .m_axis_tid       (m_axis_tid),
        .m_axis_tvalid    (m_axis_tvalid),
        .m_axis_tready    (m_axis_tready),
        .fx_m_axis_tdata  (in_tdata),
        .fx_m_axis_tid    (in_tid),
        .fx_m_axis_tvalid (in_tvalid),
        .fx_m_axis_tready (in_tready),
        .fx_s_axis_tdata  (out_tdata),
        .fx_s_axis_tid    (out_tid),
        .fx_s_axis_tvalid (out_tvalid),
        .fx_s_axis_tready (out_tready)
    );

    // The core's own enable follows the route: while bypassed it clears its hold counters,
    // so an engaged bitcrusher starts a fresh hold window.
    aud_bitcrusher #(.NUM_CH(NUM_CH)) u_crush (
        .clk            (clk),
        .nreset         (nreset),
        .enable         (active),
        .depth_sel      (depth_sel),
        .rate_sel       (rate_sel),
        .axis_rx_tdata  (in_tdata),
        .axis_rx_tid    (in_tid),
        .axis_rx_tvalid (in_tvalid),
        .axis_rx_tready (in_tready),
        .axis_tx_tdata  (crush_tdata),
        .axis_tx_tid    (crush_tid),
        .axis_tx_tvalid (crush_tvalid),
        .axis_tx_tready (crush_tready)
    );

    aud_dc_blocker #(.NUM_CH(NUM_CH), .COEF_A(aud_coeffs_pkg::CRUSH_DC_A)) u_dc (
        .clk           (clk),
        .nreset        (nreset),
        .clear         (clear),
        .s_axis_tdata  (crush_tdata),
        .s_axis_tid    (crush_tid),
        .s_axis_tvalid (crush_tvalid),
        .s_axis_tready (crush_tready),
        .m_axis_tdata  (dc_tdata),
        .m_axis_tid    (dc_tid),
        .m_axis_tvalid (dc_tvalid),
        .m_axis_tready (dc_tready)
    );

    aud_biquad #(.NUM_CH(NUM_CH)) u_lpf (
        .clk           (clk),
        .nreset        (nreset),
        .clear         (clear),
        .s_axis_tdata  (dc_tdata),
        .s_axis_tid    (dc_tid),
        .s_axis_tvalid (dc_tvalid),
        .s_axis_tready (dc_tready),
        .m_axis_tdata  (out_tdata),
        .m_axis_tid    (out_tid),
        .m_axis_tvalid (out_tvalid),
        .m_axis_tready (out_tready)
    );

endmodule
