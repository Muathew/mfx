module aud_distortion_wrap(
    input  wire        clk,
    input  wire        nreset,
    input  wire [31:0] axis_rx_tdata,
    input  wire        axis_rx_tvalid,
    output wire        axis_rx_tready,
    output wire [31:0] axis_tx_tdata,
    output wire        axis_tx_tvalid,
    input  wire        axis_tx_tready
);

    aud_distortion u_dist (
        .clk            (clk),
        .nreset         (nreset),
        .axis_rx_tdata  (axis_rx_tdata),
        .axis_rx_tvalid (axis_rx_tvalid),
        .axis_rx_tready (axis_rx_tready),
        .axis_tx_tdata  (axis_tx_tdata),
        .axis_tx_tvalid (axis_tx_tvalid),
        .axis_tx_tready (axis_tx_tready)
    );

endmodule