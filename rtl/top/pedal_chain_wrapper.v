// Plain-Verilog wrapper so the SystemVerilog pedal chain can be used as a Block Design module
// reference. Interface names (axis_rx_*, axis_tx_*) let Vivado infer two AXI4-Stream interfaces.
// PL_USER_SW goes to an external port of the same name (pins in constraints/zu3.xdc).
module aud_pedal_chain_wrap #(
    parameter DEBOUNCE_CYCLES = 1000000     // 10 ms at 100 MHz
)(
    input  wire        clk,
    input  wire        nreset,

    input  wire [7:0]  PL_USER_SW,
    output wire [7:0]  pedal_setting,       // debounced switch value -> AXI GPIO, so the PS can print it

    input  wire [31:0] axis_rx_tdata,
    input  wire [2:0]  axis_rx_tid,
    input  wire        axis_rx_tvalid,
    output wire        axis_rx_tready,

    output wire [31:0] axis_tx_tdata,
    output wire [2:0]  axis_tx_tid,
    output wire        axis_tx_tvalid,
    input  wire        axis_tx_tready
);

    aud_pedal_chain #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) u_chain (
        .clk            (clk),
        .nreset         (nreset),
        .sw             (PL_USER_SW),
        .sw_setting     (pedal_setting),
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
