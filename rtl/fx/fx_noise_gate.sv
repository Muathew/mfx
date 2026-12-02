// -----------------------------------------------------------------------------
// aud_fx_noise_gate : noise gate pedal (first in the chain, before the distortion)
//
//   s_axis -> [ noise_gate ] -> m_axis
//                \__ aud_fx_bypass __/
//
// Gating before the distortion keeps the clipper's gain from lifting pickup and cable noise.
// enable / thresh_sel come from aud_button_ctrl (BTN0 / BTN1). Bypassed = bit-exact, state
// cleared (gate closed), so engaging it never passes a burst of noise.
// Model: matlab/model/pm_noise_gate.m
// -----------------------------------------------------------------------------
module aud_fx_noise_gate #(
    parameter int NUM_CH = 2
)(
    input  logic        clk,
    input  logic        nreset,
    input  logic        enable,
    input  logic [1:0]  thresh_sel,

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
    logic [31:0] in_tdata,  out_tdata;
    logic [2:0]  in_tid,    out_tid;
    logic        in_tvalid, in_tready, out_tvalid, out_tready;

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

    aud_noise_gate #(.NUM_CH(NUM_CH)) u_gate (
        .clk           (clk),
        .nreset        (nreset),
        .clear         (clear),
        .thresh_sel    (thresh_sel),
        .s_axis_tdata  (in_tdata),
        .s_axis_tid    (in_tid),
        .s_axis_tvalid (in_tvalid),
        .s_axis_tready (in_tready),
        .m_axis_tdata  (out_tdata),
        .m_axis_tid    (out_tid),
        .m_axis_tvalid (out_tvalid),
        .m_axis_tready (out_tready)
    );

endmodule
