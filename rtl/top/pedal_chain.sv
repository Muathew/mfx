// -----------------------------------------------------------------------------
// aud_pedal_chain : the multi-effect signal chain between the I2S RX and TX IPs
//
//   I2S RX --> aud_fx_distortion --> aud_fx_bitcrusher --> I2S TX
//                     ^                      ^
//                     +-- aud_switch_ctrl ---+<-- sw[7:0]  (slide switches)
//
// Distortion first, then the bitcrusher; each pedal is truly bypassed when off, so with both
// off the audio passes bit-exact. Switch assignment: rtl/ctrl/switch_ctrl.sv, docs/switch_map.md.
// Reference model: matlab/model/pm_chain.m (checked bit-exact by matlab/run_rtl_check.m).
// -----------------------------------------------------------------------------
module aud_pedal_chain #(
    parameter int DEBOUNCE_CYCLES = 1_000_000
)(
    input  logic        clk,
    input  logic        nreset,

    input  logic [7:0]  sw,
    output logic [7:0]  sw_setting,         // switch value the pedals use (debounced), for the PS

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

    logic       dist_enable, crush_enable;
    logic [1:0] dist_drive;
    logic [2:0] crush_depth_sel, crush_rate_sel;

    // distortion -> bitcrusher
    logic [31:0] mid_tdata;
    logic [2:0]  mid_tid;
    logic        mid_tvalid, mid_tready;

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

    aud_fx_distortion u_dist (
        .clk           (clk),
        .nreset        (nreset),
        .enable        (dist_enable),
        .drive         (dist_drive),
        .s_axis_tdata  (axis_rx_tdata),
        .s_axis_tid    (axis_rx_tid),
        .s_axis_tvalid (axis_rx_tvalid),
        .s_axis_tready (axis_rx_tready),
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
