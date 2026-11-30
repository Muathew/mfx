// -----------------------------------------------------------------------------
// aud_fx_distortion : 8x oversampled hard-clipping distortion pedal
//
//                 48 kHz          384 kHz           384 kHz          48 kHz         48 kHz
//   s_axis -> [ fir_interp8 ] -> [ clipper ] -> [ fir_decim8 ] -> [ dc_blocker ] -> m_axis
//                  \______________________ aud_fx_bypass ________________________/
//
// Clipping at 8x the sample rate keeps the harmonics it creates (up to 192 kHz) away from the
// audio band; the decimation filter removes them before the rate goes back to 48 kHz. The DC
// blocker removes the offset that asymmetric clipping produces.
// enable / drive must be synchronous to clk (aud_switch_ctrl). Bypassed = bit-exact, state zeroed.
// Model: matlab/model/pm_chain.m (distortion part)
// -----------------------------------------------------------------------------
module aud_fx_distortion #(
    parameter int NUM_CH = 2
)(
    input  logic        clk,
    input  logic        nreset,
    input  logic        enable,
    input  logic [1:0]  drive,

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

    // bypass <-> interpolator, DC blocker <-> bypass
    logic [31:0] in_tdata,  out_tdata;
    logic [2:0]  in_tid,    out_tid;
    logic        in_tvalid, in_tready, out_tvalid, out_tready;

    // 384 kHz stream
    logic [31:0] up_tdata,  clip_tdata;
    logic [2:0]  up_tid,    clip_tid;
    logic        up_tlast,  clip_tlast;
    logic        up_tvalid, up_tready, clip_tvalid, clip_tready;

    // decimator -> DC blocker
    logic [31:0] dn_tdata;
    logic [2:0]  dn_tid;
    logic        dn_tvalid, dn_tready;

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

    aud_fir_interp8 #(.NUM_CH(NUM_CH)) u_up (
        .clk           (clk),
        .nreset        (nreset),
        .clear         (clear),
        .s_axis_tdata  (in_tdata),
        .s_axis_tid    (in_tid),
        .s_axis_tvalid (in_tvalid),
        .s_axis_tready (in_tready),
        .m_axis_tdata  (up_tdata),
        .m_axis_tid    (up_tid),
        .m_axis_tlast  (up_tlast),
        .m_axis_tvalid (up_tvalid),
        .m_axis_tready (up_tready)
    );

    aud_clipper u_clip (
        .clk           (clk),
        .nreset        (nreset),
        .drive         (drive),
        .s_axis_tdata  (up_tdata),
        .s_axis_tid    (up_tid),
        .s_axis_tlast  (up_tlast),
        .s_axis_tvalid (up_tvalid),
        .s_axis_tready (up_tready),
        .m_axis_tdata  (clip_tdata),
        .m_axis_tid    (clip_tid),
        .m_axis_tlast  (clip_tlast),
        .m_axis_tvalid (clip_tvalid),
        .m_axis_tready (clip_tready)
    );

    aud_fir_decim8 #(.NUM_CH(NUM_CH)) u_down (
        .clk           (clk),
        .nreset        (nreset),
        .clear         (clear),
        .s_axis_tdata  (clip_tdata),
        .s_axis_tid    (clip_tid),
        .s_axis_tlast  (clip_tlast),
        .s_axis_tvalid (clip_tvalid),
        .s_axis_tready (clip_tready),
        .m_axis_tdata  (dn_tdata),
        .m_axis_tid    (dn_tid),
        .m_axis_tvalid (dn_tvalid),
        .m_axis_tready (dn_tready)
    );

    aud_dc_blocker #(.NUM_CH(NUM_CH), .COEF_A(aud_coeffs_pkg::DIST_DC_A)) u_dc (
        .clk           (clk),
        .nreset        (nreset),
        .clear         (clear),
        .s_axis_tdata  (dn_tdata),
        .s_axis_tid    (dn_tid),
        .s_axis_tvalid (dn_tvalid),
        .s_axis_tready (dn_tready),
        .m_axis_tdata  (out_tdata),
        .m_axis_tid    (out_tid),
        .m_axis_tvalid (out_tvalid),
        .m_axis_tready (out_tready)
    );

endmodule
