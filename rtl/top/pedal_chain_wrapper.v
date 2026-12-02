// Plain-Verilog wrapper so the SystemVerilog pedal chain can be used as a Block Design module
// reference: the pedal chain between the I2S IPs plus the audio capture block.
//   axis_rx / axis_tx : AXI4-Stream from the I2S receiver / to the I2S transmitter
//   s_axi             : AXI4-Lite registers of aud_capture (dry/wet recording for the PS)
// PL_USER_SW / PL_USER_PB go to external ports of the same names (pins in constraints/zu3.xdc).
// pedal_setting: [7:0] switches, [8] noise gate on, [10:9] gate threshold (read by the PS via GPIO).
module aud_pedal_chain_wrap #(
    parameter DEBOUNCE_CYCLES = 1000000     // 10 ms at 100 MHz
)(
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF axis_rx:axis_tx:s_axi, ASSOCIATED_RESET nreset" *)
    input  wire        clk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 nreset RST" *)
    (* X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        nreset,

    input  wire [7:0]  PL_USER_SW,
    input  wire [3:0]  PL_USER_PB,
    output wire [15:0] pedal_setting,       // debounced settings -> AXI GPIO, so the PS can print them

    input  wire [31:0] axis_rx_tdata,
    input  wire [2:0]  axis_rx_tid,
    input  wire        axis_rx_tvalid,
    output wire        axis_rx_tready,

    output wire [31:0] axis_tx_tdata,
    output wire [2:0]  axis_tx_tid,
    output wire        axis_tx_tvalid,
    input  wire        axis_tx_tready,

    input  wire [11:0] s_axi_awaddr,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,
    input  wire [11:0] s_axi_araddr,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready
);

    aud_pedal_chain #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) u_chain (
        .clk            (clk),
        .nreset         (nreset),
        .sw             (PL_USER_SW),
        .btn            (PL_USER_PB),
        .status         (pedal_setting),
        .axis_rx_tdata  (axis_rx_tdata),
        .axis_rx_tid    (axis_rx_tid),
        .axis_rx_tvalid (axis_rx_tvalid),
        .axis_rx_tready (axis_rx_tready),
        .axis_tx_tdata  (axis_tx_tdata),
        .axis_tx_tid    (axis_tx_tid),
        .axis_tx_tvalid (axis_tx_tvalid),
        .axis_tx_tready (axis_tx_tready)
    );

    // dry = what the chain receives, wet = what it sends to the transmitter
    aud_capture #(.DEPTH(4096), .AW(12)) u_capture (
        .clk           (clk),
        .nreset        (nreset),
        .dry_tdata     (axis_rx_tdata),
        .dry_tid       (axis_rx_tid),
        .dry_hs        (axis_rx_tvalid && axis_rx_tready),
        .wet_tdata     (axis_tx_tdata),
        .wet_tid       (axis_tx_tid),
        .wet_hs        (axis_tx_tvalid && axis_tx_tready),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready)
    );

endmodule
