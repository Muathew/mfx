// Plain-Verilog wrapper so the SystemVerilog module can be used as a Block Design module reference.
// Interface names (axis_rx_*, axis_tx_*) let Vivado infer two AXI4-Stream interfaces
// (TDATA + TID + TVALID + TREADY).
//
// Suggested hookup in a multi-pedal design: give the bitcrusher three slide switches for
// depth_sel, three for rate_sel and one for enable (or drive them from an AXI GPIO).
module aud_bitcrusher_wrap #(
    parameter NUM_CH = 2
)(
    input  wire        clk,
    input  wire        nreset,

    input  wire        enable,
    input  wire [2:0]  depth_sel,
    input  wire [2:0]  rate_sel,

    input  wire [31:0] axis_rx_tdata,
    input  wire [2:0]  axis_rx_tid,
    input  wire        axis_rx_tvalid,
    output wire        axis_rx_tready,

    output wire [31:0] axis_tx_tdata,
    output wire [2:0]  axis_tx_tid,
    output wire        axis_tx_tvalid,
    input  wire        axis_tx_tready
);

    aud_bitcrusher #(.NUM_CH(NUM_CH)) u_crush (
        .clk            (clk),
        .nreset         (nreset),
        .enable         (enable),
        .depth_sel      (depth_sel),
        .rate_sel       (rate_sel),
        .axis_rx_tdata  (axis_rx_tdata),
        .axis_rx_tid    (axis_rx_tid),
        .axis_rx_tvalid (axis_rx_tvalid),
        .axis_rx_tready (axis_rx_tready),
        .axis_tx_tdata  (axis_tx_tdata),
        .axis_tx_tid    (axis_tx_tid),
        .axis_tx_tvalid (axis_tx_tvalid),
        .axis_tx_tready (axis_tx_tready)
    );

endmodule
