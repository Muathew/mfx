// -----------------------------------------------------------------------------
// aud_pedal_chain : the multi-effect signal chain between the I2S RX and TX IPs
//
//   I2S RX --> aud_fx_noise_gate --> aud_fx_distortion --> aud_fx_bitcrusher --> I2S TX
//                     ^                      ^                      ^
//                     +-- aud_button_ctrl    +--- aud_switch_ctrl --+<-- sw[7:0]  (slide switches)
//                          ^-- btn[3:0] (push buttons)
//
// Noise gate, distortion, bitcrusher; each pedal is truly bypassed when off, so with all of them
// off the audio passes bit-exact. Controls: rtl/ctrl/switch_ctrl.sv, rtl/ctrl/button_ctrl.sv,
// docs/switch_map.md.
// Reference model: matlab/model/pm_chain.m (checked bit-exact by matlab/run_rtl_check.m).
// -----------------------------------------------------------------------------
module aud_pedal_chain #(
    parameter int DEBOUNCE_CYCLES = 1_000_000
)(
    input  logic        clk,
    input  logic        nreset,

    input  logic [7:0]  sw,
    input  logic [3:0]  btn,
    // settings the pedals use (debounced), for the PS:
    // [7:0] slide switches, [8] noise gate on, [10:9] gate threshold select
    output logic [15:0] status,

    // I2S Rx AXIS (slave side of this block)
    input  logic [31:0] axis_rx_tdata,
    input  logic [2:0]  axis_rx_tid,
    input  logic        axis_rx_tvalid,
    output logic        axis_rx_tready,

    // I2S Tx AXIS (master side of this block)
    output logic [31:0] axis_tx_tdata,
    output logic [2:0]  axis_tx_tid,
    output logic        axis_tx_tvalid,
    input  logic        axis_tx_tready
);

    logic       gate_enable;
    logic [1:0] gate_sel;
    logic [7:0] sw_setting;
    logic       dist_enable, crush_enable;
    logic [1:0] dist_drive;
    logic [2:0] crush_depth_sel, crush_rate_sel;

    // gate -> distortion -> bitcrusher
    logic [31:0] gated_tdata, mid_tdata;
    logic [2:0]  gated_tid,   mid_tid;
    logic        gated_tvalid, gated_tready, mid_tvalid, mid_tready;

    assign status = {5'b0, gate_sel, gate_enable, sw_setting};

    aud_button_ctrl #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) u_buttons (
        .clk         (clk),
        .nreset      (nreset),
        .btn         (btn),
        .gate_enable (gate_enable),
        .gate_sel    (gate_sel)
    );

    aud_switch_ctrl #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) u_ctrl (
        .clk             (clk),
        .nreset          (nreset),
        .sw              (sw),
        .dist_enable     (dist_enable),
        .dist_drive      (dist_drive),
        .crush_enable    (crush_enable),
        .crush_depth_sel (crush_depth_sel),
        .crush_rate_sel  (crush_rate_sel),
        .setting_o       (sw_setting)
    );

    aud_fx_noise_gate u_gate (
        .clk           (clk),
        .nreset        (nreset),
        .enable        (gate_enable),
        .thresh_sel    (gate_sel),
        .s_axis_tdata  (axis_rx_tdata),
        .s_axis_tid    (axis_rx_tid),
        .s_axis_tvalid (axis_rx_tvalid),
        .s_axis_tready (axis_rx_tready),
        .m_axis_tdata  (gated_tdata),
        .m_axis_tid    (gated_tid),
        .m_axis_tvalid (gated_tvalid),
        .m_axis_tready (gated_tready)
    );

    aud_fx_distortion u_dist (
        .clk           (clk),
        .nreset        (nreset),
        .enable        (dist_enable),
        .drive         (dist_drive),
        .s_axis_tdata  (gated_tdata),
        .s_axis_tid    (gated_tid),
        .s_axis_tvalid (gated_tvalid),
        .s_axis_tready (gated_tready),
        .m_axis_tdata  (mid_tdata),
        .m_axis_tid    (mid_tid),
        .m_axis_tvalid (mid_tvalid),
        .m_axis_tready (mid_tready)
    );

    aud_fx_bitcrusher u_crush (
        .clk           (clk),
        .nreset        (nreset),
        .enable        (crush_enable),
        .depth_sel     (crush_depth_sel),
        .rate_sel      (crush_rate_sel),
        .s_axis_tdata  (mid_tdata),
        .s_axis_tid    (mid_tid),
        .s_axis_tvalid (mid_tvalid),
        .s_axis_tready (mid_tready),
        .m_axis_tdata  (axis_tx_tdata),
        .m_axis_tid    (axis_tx_tid),
        .m_axis_tvalid (axis_tx_tvalid),
        .m_axis_tready (axis_tx_tready)
    );

endmodule
