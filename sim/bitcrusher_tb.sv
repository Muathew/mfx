// -----------------------------------------------------------------------------
// Unit testbench for aud_bitcrusher (no wrapper, no block design)
//
//  * stimulus : stereo test tone generated on the fly, interleaved L/R with TID 0/1 like the
//               I2S receiver:  L = 0.9 FS 997 Hz sine, R = 0.5 FS 2531 Hz sine (fs = 48 kHz;
//                 prime frequencies so held samples never repeat by symmetry of the sine)
//               metadata / preamble nibbles are random so their pass-through is checked
//  * sweep    : every depth_sel x rate_sel value, 8 x 8 = 64 segments (values 5..7 check the
//               clamp to the strongest setting: 2 bit, /16), then bypass,
//               then a stress phase where the controls change randomly while audio streams
//  * stress   : random gaps on the input (tvalid) and random back-pressure on the output (tready)
//
//  Checks, for every output word:
//   1. exact match against a closed-form spec model (independent of the RTL's counter logic):
//          out_k = trunc_B( in_{N*floor(k/N)} )      k = per-channel sample index in the segment
//      with trunc_B(x) = (x >>> (24-B)) <<< (24-B), and metadata/preamble/TID unchanged
//   2. downsampling property : a channel's output may only change at k % N == 0, and at full
//                              depth it must change once per hold window (effective rate fs/N)
//   3. bit-depth property    : the (24-B) LSBs are zero, at most 2^B distinct levels per segment
//   4. AXIS protocol         : tdata/tid stable while tvalid && !tready, every input comes out once
//
//  Output: a per-segment table on the console and bitcrusher_out.csv (seg,en,bits,N,ch,k,in,out)
//  for plotting. In the waveform viewer show in_l/out_l and in_r/out_r as signed analog.
//
//  Written in the SystemVerilog subset shared by xsim and Icarus Verilog (-g2012).
// -----------------------------------------------------------------------------
module test_bitcrusher;

timeunit 1ns;
timeprecision 100ps;

localparam int  FRAMES = 100;           // stereo frames per sweep segment; not a multiple of 8/16
                                        // on purpose, so stale hold counters would be caught
localparam int  STRESS_FRAMES = 400;
localparam real FS = 48000.0;
localparam real PI = 3.14159265358979;

// Spec tables - what each select value must do (bits / factor, independent of the RTL masks)
function automatic int bits_of(input int sel);
    case (sel)
        0: return 24;  1: return 12;  2: return 8;  3: return 4;  default: return 2;  // 4..7 clamp
    endcase
endfunction

function automatic int fact_of(input int sel);
    case (sel)
        0: return 1;   1: return 2;   2: return 4;   3: return 8;   default: return 16; // 4..7 clamp
    endcase
endfunction

// ---------------- DUT ----------------
logic        clk = 1'b0, nreset = 1'b0;
logic        enable    = 1'b0;
logic [2:0]  depth_sel = '0;
logic [2:0]  rate_sel  = '0;
logic [31:0] axis_rx_tdata  = '0;
logic [2:0]  axis_rx_tid    = '0;
logic        axis_rx_tvalid = 1'b0;
logic        axis_rx_tready;
logic [31:0] axis_tx_tdata;
logic [2:0]  axis_tx_tid;
logic        axis_tx_tvalid;
logic        axis_tx_tready = 1'b1;

aud_bitcrusher #(.NUM_CH(2)) DUT0 (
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

// 100 MHz clock
initial forever #5 clk = ~clk;

// Reset: release synchronously after 10 clocks
initial begin
    repeat (10) @(posedge clk);
    nreset <= 1'b1;
end

// Random output back-pressure (ready low ~40 % of the time) after reset
always @(posedge clk) begin
    if (!nreset) axis_tx_tready <= 1'b1;
    else         axis_tx_tready <= ($urandom_range(9, 0) >= 4);
end

// ---------------- waveform helpers (set to signed decimal / analog) ----------------
logic signed [23:0] in_l = '0, in_r = '0, out_l = '0, out_r = '0;
always @(posedge clk) begin
    if (axis_rx_tvalid && axis_rx_tready) begin
        if (axis_rx_tid == 0) in_l <= axis_rx_tdata[27:4]; else in_r <= axis_rx_tdata[27:4];
    end
    if (axis_tx_tvalid && axis_tx_tready) begin
        if (axis_tx_tid == 0) out_l <= axis_tx_tdata[27:4]; else out_r <= axis_tx_tdata[27:4];
    end
end

// ---------------- test tone + model helpers ----------------
int n_tone_l = 0, n_tone_r = 0;         // free-running per-channel sample counters (continuous phase)

function automatic logic signed [23:0] tone(input int ch, input int n);
    real amp, f;
    amp = (ch == 0) ? 0.9    : 0.5;
    f   = (ch == 0) ? 997.0  : 2531.0;
    return $rtoi(amp * 8388607.0 * $sin(2.0 * PI * f * n / FS));
endfunction

function automatic logic signed [23:0] trunc_bits(input logic signed [23:0] x, input int b);
    return (x >>> (24 - b)) <<< (24 - b);
endfunction

// ---------------- scoreboard (parallel queues, one entry per expected output word) ----------------
logic [31:0]        q_data[$];          // expected TDATA
logic [2:0]         q_tid[$];
bit                 q_chk[$];           // 0 during the random-control stress phase (audio not predicted)
int                 q_k[$];             // per-channel index within the segment
logic signed [23:0] q_in[$];            // the input sample of this transfer

int errors = 0, n_in = 0, n_out = 0, seg = 0;
int fo;

// Current-segment state, written by the stimulus, read by the monitor
bit                 cur_en   = 1'b0;
int                 cur_bits = 24, cur_fact = 1;
logic signed [23:0] seg_in [2][FRAMES];        // input history of this segment, per channel

// Per-segment statistics gathered by the monitor
int                 st_updates [2];
int                 st_nlevels [2];
bit                 st_seen    [2][4096];      // level bitmap, used for depths <= 12 bits
logic signed [23:0] st_prev    [2];
bit                 st_first   [2];

// ---------------- stimulus helpers ----------------
task automatic send_word(input logic [31:0] w, input logic [2:0] id);
    repeat ($urandom_range(3, 0)) begin     // random gap between input samples (0..3 idle cycles)
        axis_rx_tvalid <= 1'b0;
        @(posedge clk);
    end
    axis_rx_tdata  <= w;
    axis_rx_tid    <= id;
    axis_rx_tvalid <= 1'b1;
    do @(posedge clk); while (!axis_rx_tready);   // tready sampled at the edge = transfer happened
    axis_rx_tvalid <= 1'b0;
    n_in++;
endtask

task automatic drain();
    while (q_data.size() != 0) @(posedge clk);
    repeat (4) @(posedge clk);
endtask

task automatic apply_ctrl(input bit en, input int d, input int r);
    enable    <= en;
    depth_sel <= 3'(d);
    rate_sel  <= 3'(r);
    repeat (6) @(posedge clk);          // 2 sync flops + decode register + restart detect, with margin
endtask

task automatic push_exp(input logic [31:0] e, input int c, input bit chk, input int k,
                        input logic signed [23:0] x);
    q_data.push_back(e);
    q_tid.push_back(3'(c));
    q_chk.push_back(chk);
    q_k.push_back(k);
    q_in.push_back(x);
endtask

function automatic int next_tone_idx(input int c);
    if (c == 0) begin n_tone_l++; return n_tone_l - 1; end
    else        begin n_tone_r++; return n_tone_r - 1; end
endfunction

// One checked segment of FRAMES stereo frames with fixed controls
task automatic run_segment(input bit en, input int d, input int r);
    logic signed [23:0] x, src;
    logic [31:0]        w, e;
    int                 b, n, exp_upd;
    string              lvl_l, lvl_r;

    b = bits_of(d);
    n = fact_of(r);
    seg++;
    cur_en = en; cur_bits = b; cur_fact = n;
    for (int c = 0; c < 2; c++) begin
        for (int i = 0; i < 4096; i++) st_seen[c][i] = 1'b0;
        st_nlevels[c] = 0;
        st_updates[c] = 0;
        st_first[c]   = 1'b1;
    end

    for (int f = 0; f < FRAMES; f++) begin
        for (int c = 0; c < 2; c++) begin
            x = tone(c, next_tone_idx(c));
            w = {4'($urandom), x, 4'($urandom)};
            seg_in[c][f] = x;
            src = en ? seg_in[c][(f / n) * n] : x;           // closed-form sample & hold
            e   = {w[31:28], (en ? trunc_bits(src, b) : x), w[3:0]};
            push_exp(e, c, 1'b1, f, x);
            send_word(w, 3'(c));
        end
    end
    drain();

    lvl_l = "-";
    lvl_r = "-";
    if (en && b <= 12) begin
        lvl_l = $sformatf("%0d", st_nlevels[0]);
        lvl_r = $sformatf("%0d", st_nlevels[1]);
    end
    $display("%4d  %3s  %4d  %3d  %8.0f  %8.0f | %6s %7d | %6s %7d",
             seg, en ? "on" : "off", en ? b : 24, en ? n : 1,
             en ? FS / n : FS, en ? FS / (2 * n) : FS / 2,
             lvl_l, st_updates[0], lvl_r, st_updates[1]);

    // Segment-level properties
    exp_upd = (FRAMES + n - 1) / n - 1;             // hold windows in the segment - 1
    for (int c = 0; c < 2; c++) begin
        if (en && b <= 12 && st_nlevels[c] > (1 << b)) begin
            $error("seg %0d ch %0d: %0d levels for a %0d-bit depth", seg, c, st_nlevels[c], b);
            errors++;
        end
        // At full depth the tone changes every window, so the output must update once per window
        // (a symmetric sine can repeat a value by chance, so allow one less)
        if (en && b == 24 && (st_updates[c] > exp_upd || st_updates[c] < exp_upd - 1)) begin
            $error("seg %0d ch %0d: %0d output updates, expected %0d for N=%0d",
                   seg, c, st_updates[c], exp_upd, n);
            errors++;
        end
    end
endtask

// ---------------- main sequence ----------------
bit stress_stop = 1'b0;

initial begin : main
    logic signed [23:0] x;
    logic [31:0]        w;

    @(posedge nreset);
    fo = $fopen("bitcrusher_out.csv", "w");
    $fdisplay(fo, "seg,en,bits,N,ch,k,in,out");
    repeat (5) @(posedge clk);

    $display("");
    $display(" seg   en  bits    N    fs_eff   nyquist |  L lvls L upd   |  R lvls R upd");
    $display("------------------------------------------------------------------------------");

    // Full sweep. Rate is the outer loop:
    //  - first depth of a new factor: the factor change itself must restart the hold windows
    //  - otherwise the factor is unchanged (incl. the clamped selects 4..7 = /16), so pulse
    //    bypass in between (bypass must clear the windows)
    for (int r = 0; r < 8; r++) begin
        for (int d = 0; d < 8; d++) begin
            if (d != 0 || (r != 0 && fact_of(r) == fact_of(r - 1))) apply_ctrl(1'b0, d, r);
            apply_ctrl(1'b1, d, r);
            run_segment(1'b1, d, r);
        end
    end

    // Bypass with the most extreme settings selected: must be bit-exact pass-through
    apply_ctrl(1'b0, 7, 7);
    run_segment(1'b0, 7, 7);

    // Stress: controls change at random moments while audio streams.
    // Audio values are not predicted here; TID, metadata, preamble, ordering and protocol are.
    stress_stop = 1'b0;
    fork
        begin
            while (!stress_stop) begin
                repeat ($urandom_range(60, 1)) @(posedge clk);
                enable    <= ($urandom_range(3, 0) != 0);
                depth_sel <= 3'($urandom);
                rate_sel  <= 3'($urandom);
            end
        end
        begin
            for (int f = 0; f < STRESS_FRAMES; f++) begin
                for (int c = 0; c < 2; c++) begin
                    x = tone(c, next_tone_idx(c));
                    w = {4'($urandom), x, 4'($urandom)};
                    push_exp(w, c, 1'b0, 0, x);
                    send_word(w, 3'(c));
                end
            end
            stress_stop = 1'b1;
        end
    join
    drain();
    $display(" stress: %0d samples with random control changes - tid/metadata/preamble/order checked",
             2 * STRESS_FRAMES);

    // Recovery after the stress phase: one more fully checked segment
    apply_ctrl(1'b1, 3, 2);         // make sure the next rate setting differs from what stress left
    apply_ctrl(1'b1, 4, 5);
    run_segment(1'b1, 4, 5);

    $display("------------------------------------------------------------------------------");
    $display("Done: %0d in, %0d out, %0d segments, %0d errors", n_in, n_out, seg, errors);
    if (errors == 0 && n_in == n_out) $display("RESULT: PASS");
    else                              $display("RESULT: FAIL");
    $fclose(fo);
    $finish;
end

// ---------------- monitor / checker ----------------
logic [31:0]        m_data;
logic [2:0]         m_tid;
bit                 m_chk;
int                 m_k, m_c, m_s, m_lvl;
logic signed [23:0] m_in, m_o;

always @(posedge clk) begin
    if (nreset && axis_tx_tvalid && axis_tx_tready) begin
        n_out++;
        if (q_data.size() == 0) begin
            $error("Output with no expected sample");
            errors++;
        end else begin
            m_data = q_data.pop_front();
            m_tid  = q_tid.pop_front();
            m_chk  = q_chk.pop_front();
            m_k    = q_k.pop_front();
            m_in   = q_in.pop_front();
            m_o    = axis_tx_tdata[27:4];
            m_c    = m_tid;

            // TID + metadata + preamble always pass through
            if (axis_tx_tid !== m_tid || axis_tx_tdata[31:28] !== m_data[31:28]
                                      || axis_tx_tdata[3:0]   !== m_data[3:0]) begin
                $error("Framing mismatch #%0d: got %h tid=%0d, expected %h tid=%0d",
                       n_out, axis_tx_tdata, axis_tx_tid, m_data, m_tid);
                errors++;
            end
            if ($isunknown(axis_tx_tdata)) begin
                $error("X/Z on output #%0d: %h", n_out, axis_tx_tdata);
                errors++;
            end

            if (m_chk) begin
                // 1. exact spec model
                if (axis_tx_tdata !== m_data) begin
                    $error("seg %0d ch %0d k %0d (B=%0d N=%0d en=%0d): got %0d expected %0d (in %0d)",
                           seg, m_c, m_k, cur_bits, cur_fact, cur_en, m_o, $signed(m_data[27:4]), m_in);
                    errors++;
                end
                if (cur_en) begin
                    // 2. output may only change at the start of a hold window
                    if (!st_first[m_c] && m_o !== st_prev[m_c]) begin
                        st_updates[m_c]++;
                        if (m_k % cur_fact != 0) begin
                            $error("seg %0d ch %0d: output changed at k=%0d, not a multiple of N=%0d",
                                   seg, m_c, m_k, cur_fact);
                            errors++;
                        end
                    end
                    // 3. nulled LSBs really are zero, count distinct levels
                    m_s = 24 - cur_bits;
                    if (m_s > 0 && (m_o & ((24'sd1 <<< m_s) - 24'sd1)) != 0) begin
                        $error("seg %0d ch %0d: LSBs not cleared for B=%0d: %h", seg, m_c, cur_bits, m_o);
                        errors++;
                    end
                    if (cur_bits <= 12) begin
                        m_lvl = (m_o >>> m_s) + 2048;       // signed level index -> 0..4095
                        if (!st_seen[m_c][m_lvl]) begin
                            st_seen[m_c][m_lvl] = 1'b1;
                            st_nlevels[m_c]++;
                        end
                    end
                end
                st_prev[m_c]  = m_o;
                st_first[m_c] = 1'b0;
                $fdisplay(fo, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                          seg, cur_en, cur_bits, cur_fact, m_c, m_k, m_in, m_o);
            end
        end
    end
end

// ---------------- protocol check: tdata/tid stable while tvalid && !tready ----------------
logic [31:0] hold_d = '0;
logic [2:0]  hold_t = '0;
logic        holding = 1'b0;
always @(posedge clk) begin
    if (nreset) begin
        if (holding && !(axis_tx_tvalid && axis_tx_tdata === hold_d && axis_tx_tid === hold_t)) begin
            $error("AXIS protocol violation on output: tvalid/tdata/tid changed while stalled");
            errors++;
        end
        holding <= axis_tx_tvalid && !axis_tx_tready;
        hold_d  <= axis_tx_tdata;
        hold_t  <= axis_tx_tid;
    end
end

endmodule
