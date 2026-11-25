// -----------------------------------------------------------------------------
// aud_bitcrusher : bit-depth reduction + sample-rate reduction between the Xilinx
//                  I2S RX and I2S TX IPs (AXI4-Stream in -> AXI4-Stream out)
//
// TDATA layout used by the Xilinx I2S Receiver/Transmitter:
//   TDATA[31:28] : metadata   (passed through untouched)
//   TDATA[27:4]  : 24-bit signed audio sample (a 16-bit IP config fills [27:12], [11:4] = 0)
//   TDATA[3:0]   : AES-style preamble / channel flags (passed through untouched)
//   TID[2:0]     : audio channel id (0 = left, 1 = right for a stereo pair) - MUST be forwarded
//
// Signal flow per accepted sample (channel ch = TID):
//
//   raw --> [sample & hold, per channel, factor N] --> [null LSBs, keep B bits] --> out
//
//   * Downsampling (rate_sel): a zero-order hold. Every N-th sample of a channel is captured
//     and repeated for the next N-1 samples of that channel. The stream rate (fs) is unchanged,
//     the *effective* sample rate becomes fs/N, so the Nyquist frequency becomes fs/(2N).
//     There is deliberately no anti-alias filter: the aliasing is the sound of the effect.
//     Each channel has its own counter and hold register, so L and R never mix.
//
//       rate_sel :   0     1     2     3     4..7
//       N        :   1     2     4     8    16
//       @48 kHz  : 48k   24k   12k    6k    3k   (effective fs)
//       Nyquist  : 24k   12k    6k    3k  1.5k
//
//   * Bit-depth reduction (depth_sel): the low (24-B) bits are nulled with an AND mask, which is
//     the same as {sample[23 -: B], {(24-B){1'b0}}}. In two's complement this rounds towards
//     -infinity (truncation), giving at most 2^B output levels.
//
//       depth_sel:   0     1     2     3     4..7
//       B (bits) :  24    12     8     4     2
//
//     (The board's I2S IPs run at C_DWIDTH = 16, so depths >= 16 bits would be inaudible -
//      hence the table jumps from 24 (off) straight to 12.)
//
//   Select values above 4 clamp to the strongest setting, so no switch pattern is undefined.
//
//   * enable = 0 bypasses the effect (sample passes untouched) and clears the hold counters.
//     Changing rate_sel also restarts the hold windows, so a new setting takes effect on the
//     very next sample instead of after up to 15 stale samples.
//
// Control inputs may come straight from board switches: they are synchronised to clk here.
// Latency is one clock (single-entry AXIS register slice, full throughput), same as aud_distortion.
// -----------------------------------------------------------------------------
module aud_bitcrusher #(
    parameter int NUM_CH = 2                // channels on the stream (TID = 0 .. NUM_CH-1)
)(
    input  logic        clk,
    input  logic        nreset,

    // Effect controls (asynchronous, e.g. slide switches)
    input  logic        enable,             // 1 = effect on, 0 = bypass
    input  logic [2:0]  depth_sel,          // bit depth, see table above
    input  logic [2:0]  rate_sel,           // downsampling factor, see table above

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

    localparam int CH_W  = (NUM_CH > 1) ? $clog2(NUM_CH) : 1;
    localparam int NSLOT = 1 << CH_W;       // one hold slot for every value the TID index can take

    // ---------------- lookup tables ----------------
    // Mask that keeps the top B bits of the 24-bit sample
    function automatic logic [23:0] depth_mask(input logic [2:0] sel);
        case (sel)
            3'd0:    return 24'hFF_FFFF;    // 24 bit (no reduction)
            3'd1:    return 24'hFF_F000;    // 12 bit
            3'd2:    return 24'hFF_0000;    //  8 bit
            3'd3:    return 24'hF0_0000;    //  4 bit
            default: return 24'hC0_0000;    //  2 bit
        endcase
    endfunction

    // Downsampling factor minus one (= last value of the hold counter)
    function automatic logic [3:0] rate_last(input logic [2:0] sel);
        case (sel)
            3'd0:    return 4'd0;           // /1  (no reduction)
            3'd1:    return 4'd1;           // /2
            3'd2:    return 4'd3;           // /4
            3'd3:    return 4'd7;           // /8
            default: return 4'd15;          // /16
        endcase
    endfunction

    // ---------------- control synchroniser + decode ----------------
    (* ASYNC_REG = "TRUE" *) logic [6:0] ctrl_meta, ctrl_sync;
    logic        en_q;
    logic [23:0] mask_q;
    logic [3:0]  last_q, last_d;
    logic        restart;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            ctrl_meta <= '0;
            ctrl_sync <= '0;
            en_q      <= 1'b0;
            mask_q    <= '1;
            last_q    <= '0;
            last_d    <= '0;
        end else begin
            ctrl_meta <= {enable, depth_sel, rate_sel};
            ctrl_sync <= ctrl_meta;
            en_q      <= ctrl_sync[6];
            mask_q    <= depth_mask(ctrl_sync[5:3]);
            last_q    <= rate_last(ctrl_sync[2:0]);
            last_d    <= last_q;
        end
    end

    // One-cycle pulse when the downsampling factor has just changed
    assign restart = (last_q != last_d);

    // ---------------- AXIS decomposition ----------------
    logic signed [23:0] raw_audio;
    logic signed [23:0] held_audio;
    logic signed [23:0] processed_audio;
    logic        [3:0]  meta_data;
    logic        [3:0]  preamble;
    logic               rx_hs;

    assign meta_data = axis_rx_tdata[31:28];
    assign raw_audio = axis_rx_tdata[27:4];
    assign preamble  = axis_rx_tdata[3:0];

    // Accept a new sample when the output register is empty or being drained this cycle
    assign axis_rx_tready = !axis_tx_tvalid || axis_tx_tready;
    assign rx_hs          = axis_rx_tvalid && axis_rx_tready;

    // ---------------- per-channel sample & hold ----------------
    logic [CH_W-1:0]    ch;
    logic        [3:0]  hold_cnt [NSLOT];   // position inside the current hold window
    logic signed [23:0] hold_smp [NSLOT];   // sample captured at the start of the window
    logic        [3:0]  cnt_cur;
    logic               capture;

    assign ch      = axis_rx_tid[CH_W-1:0];
    assign cnt_cur = restart ? 4'd0 : hold_cnt[ch];
    assign capture = (cnt_cur == 4'd0);     // first sample of a window: take it, else repeat the held one

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            for (int i = 0; i < NSLOT; i++) begin
                hold_cnt[i] <= '0;
                hold_smp[i] <= '0;
            end
        end else begin
            // Bypass or new rate setting: every channel starts a fresh window
            if (!en_q || restart)
                for (int i = 0; i < NSLOT; i++) hold_cnt[i] <= '0;

            if (rx_hs) begin
                if (capture)
                    hold_smp[ch] <= raw_audio;
                if (en_q)
                    hold_cnt[ch] <= (cnt_cur >= last_q) ? 4'd0 : cnt_cur + 4'd1;
            end
        end
    end

    // ---------------- datapath ----------------
    always_comb begin
        held_audio = capture ? raw_audio : hold_smp[ch];
        if (en_q)
            processed_audio = held_audio & mask_q;  // null the LSBs
        else
            processed_audio = raw_audio;            // bypass
    end

    // Output register stage (single-entry AXIS register slice, full throughput)
    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            axis_tx_tdata  <= '0;
            axis_tx_tid    <= '0;
            axis_tx_tvalid <= 1'b0;
        end else if (rx_hs) begin
            axis_tx_tdata  <= {meta_data, processed_audio, preamble};
            axis_tx_tid    <= axis_rx_tid;      // keep L/R channel identity
            axis_tx_tvalid <= 1'b1;
        end else if (axis_tx_tready) begin
            axis_tx_tvalid <= 1'b0;             // downstream took the sample, nothing new arrived
        end
    end

endmodule
