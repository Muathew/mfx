// Plain-Verilog wrapper so the SystemVerilog module can be used as a Block Design module reference.
// Interface names (axis_rx_*, axis_tx_*) let Vivado infer two AXI4-Stream interfaces
// (TDATA + TID + TVALID + TREADY).
module aud_distortion_wrap(
    input  wire        clk,
    input  wire        nreset,

    input  wire [31:0] axis_rx_tdata,
    input  wire [2:0]  axis_rx_tid,
    input  wire        axis_rx_tvalid,
    output wire        axis_rx_tready,

    output wire [31:0] axis_tx_tdata,
    output wire [2:0]  axis_tx_tid,
    output wire        axis_tx_tvalid,
    input  wire        axis_tx_tready
);

    aud_distortion u_dist (
        .clk            (clk),
        .nreset         (nreset),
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
