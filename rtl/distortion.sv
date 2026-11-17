// -----------------------------------------------------------------------------
// aud_distortion : hard-clipping distortion between Xilinx I2S RX and I2S TX IPs
//
// The Xilinx I2S Receiver/Transmitter exchange audio over AXI4-Stream with:
//   TDATA[31:28] : metadata   (passed through untouched)
//   TDATA[27:4]  : 24-bit signed audio sample
//   TDATA[3:0]   : AES-style preamble / channel flags (passed through untouched)
//   TID[2:0]     : audio channel id (0 = left, 1 = right for a stereo pair)
//
// TID MUST be forwarded. The transmitter uses it to place every sample in the correct
// I2S slot; if it is dropped (tied to 0) the transmitter sees "left, left, left..." and
// the codec receives silence.
// -----------------------------------------------------------------------------
module aud_distortion(
    input  logic        clk,
    input  logic        nreset,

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

    localparam logic signed [23:0] THRESHOLD = 24'sh200000;  // 1/4 full scale

    logic signed [23:0] raw_audio;
    logic signed [23:0] processed_audio;
    logic        [3:0]  meta_data;
    logic        [3:0]  preamble;

    // IP signal decomposition
    assign meta_data = axis_rx_tdata[31:28];
    assign raw_audio = axis_rx_tdata[27:4];
    assign preamble  = axis_rx_tdata[3:0];

    // Accept a new sample when the output register is empty or being drained this cycle
    assign axis_rx_tready = !axis_tx_tvalid || axis_tx_tready;

    // Hard clipper
    always_comb begin
        if (raw_audio > THRESHOLD)
            processed_audio = THRESHOLD;
        else if (raw_audio < -THRESHOLD)
            processed_audio = -THRESHOLD;
        else
            processed_audio = raw_audio;
    end

    // Output register stage (single-entry AXIS register slice, full throughput)
    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            axis_tx_tdata  <= '0;
            axis_tx_tid    <= '0;
            axis_tx_tvalid <= 1'b0;
        end else if (axis_rx_tvalid && axis_rx_tready) begin
            axis_tx_tdata  <= {meta_data, processed_audio, preamble};
            axis_tx_tid    <= axis_rx_tid;      // keep L/R channel identity
            axis_tx_tvalid <= 1'b1;
        end else if (axis_tx_tready) begin
            axis_tx_tvalid <= 1'b0;             // downstream took the sample, nothing new arrived
        end
    end

endmodule
