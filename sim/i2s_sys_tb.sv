// -----------------------------------------------------------------------------
// System-level testbench: codec model -> I2S RX IP -> [DUT] -> I2S TX IP -> codec
//
// Uses the *real* Xilinx I2S Receiver / Transmitter IPs (same configuration as the
// block design: C_DWIDTH=24, 2 channels, RX = clock master, TX = slave) so the AXI4-Stream
// handshake, TDATA layout and TID usage are exactly what the hardware sees.
//
//   MODE = 0 : RX -> TX direct (reference loopback, known to work on the board)
//   MODE = 1 : RX -> aud_distortion_wrap -> TX with TID forced to 0 (negative control: what the original
//              wrapper did, which had no TID port). Expected result: FAIL (silence)
//   MODE = 2 : RX -> aud_distortion_wrap -> TX with TID passed through (the fix). Expected result: PASS
//
// The codec model (ADC side) plays a stereo test signal (L = 0.9FS 1kHz sine, R = 0.3FS 2kHz sine)
// and the DAC side decodes what the TX IP puts on sdata_0_out. The checker then compares the
// decoded L/R samples against the expected (clipped) stimulus.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

`ifndef RX_MOD
 `define RX_MOD i2s_rx_ip
`endif
`ifndef TX_MOD
 `define TX_MOD i2s_tx_ip
`endif

module i2s_sys_tb #(
    parameter int MODE      = 0,
    parameter int THRESH    = 24'h200000,   // clipper threshold used by the DUT (distortion.sv)
    parameter int N_FRAMES  = 500,
    parameter int MAX_LAG   = 200
);

    // ---------------- clocks / resets ----------------
    logic aclk  = 1'b0;                 // 100 MHz AXI / AXIS clock (pl_clk0)
    logic mclk  = 1'b0;                 // 12.288 MHz audio master clock
    logic aresetn = 1'b1;
    logic mrst    = 1'b0;
    always #5.0       aclk = ~aclk;
    always #40.690    mclk = ~mclk;

    // ---------------- AXI-Lite (shared write master, two slaves) ----------------
    logic [7:0]  rx_awaddr, tx_awaddr;
    logic        rx_awvalid = 0, tx_awvalid = 0, rx_awready, tx_awready;
    logic [31:0] rx_wdata, tx_wdata;
    logic        rx_wvalid = 0, tx_wvalid = 0, rx_wready, tx_wready;
    logic        rx_bvalid, tx_bvalid;
    logic [1:0]  rx_bresp, tx_bresp;

    task automatic axi_wr_rx(input [7:0] a, input [31:0] d);
        @(posedge aclk); rx_awaddr <= a; rx_awvalid <= 1; rx_wdata <= d; rx_wvalid <= 1;
        fork
            begin do @(posedge aclk); while (!rx_awready); rx_awvalid <= 0; end
            begin do @(posedge aclk); while (!rx_wready);  rx_wvalid  <= 0; end
        join
        do @(posedge aclk); while (!rx_bvalid);
        $display("[%0t] RX AXI write %02h <= %h  bresp=%0d", $time, a, d, rx_bresp);
    endtask
    task automatic axi_wr_tx(input [7:0] a, input [31:0] d);
        @(posedge aclk); tx_awaddr <= a; tx_awvalid <= 1; tx_wdata <= d; tx_wvalid <= 1;
        fork
            begin do @(posedge aclk); while (!tx_awready); tx_awvalid <= 0; end
            begin do @(posedge aclk); while (!tx_wready);  tx_wvalid  <= 0; end
        join
        do @(posedge aclk); while (!tx_bvalid);
        $display("[%0t] TX AXI write %02h <= %h  bresp=%0d", $time, a, d, tx_bresp);
    endtask

    logic        rx_arvalid = 0, rx_arready, rx_rvalid;
    logic [7:0]  rx_araddr;
    logic [31:0] rx_rdata;
    task automatic axi_rd_rx(input [7:0] a);
        @(posedge aclk); rx_araddr <= a; rx_arvalid <= 1;
        do @(posedge aclk); while (!rx_arready);
        rx_arvalid <= 0;
        do @(posedge aclk); while (!rx_rvalid);
        $display("[%0t] RX AXI read  %02h => %h", $time, a, rx_rdata);
    endtask

    // ---------------- I2S wires ----------------
    logic sclk, lrclk, sdata_from_tx;
    logic sdata_to_rx = 1'b0;

    // ---------------- AXI-Stream wires ----------------
    logic [31:0] rx_tdata, tx_tdata;
    logic [2:0]  rx_tid,   tx_tid;
    logic        rx_tvalid, rx_tready, tx_tvalid, tx_tready;
    logic [2:0]  dut_tid_out;  // TID produced by the DUT

    // ---------------- Real IPs ----------------
    `RX_MOD u_rx (
        .s_axi_ctrl_aclk(aclk), .s_axi_ctrl_aresetn(aresetn),
        .aud_mclk(mclk), .aud_mrst(mrst),
        .m_axis_aud_aclk(aclk), .m_axis_aud_aresetn(aresetn),
        .s_axi_ctrl_awvalid(rx_awvalid), .s_axi_ctrl_awready(rx_awready), .s_axi_ctrl_awaddr(rx_awaddr),
        .s_axi_ctrl_wvalid(rx_wvalid),   .s_axi_ctrl_wready(rx_wready),   .s_axi_ctrl_wdata(rx_wdata),
        .s_axi_ctrl_bvalid(rx_bvalid),   .s_axi_ctrl_bready(1'b1),        .s_axi_ctrl_bresp(rx_bresp),
        .s_axi_ctrl_arvalid(rx_arvalid), .s_axi_ctrl_arready(rx_arready), .s_axi_ctrl_araddr(rx_araddr),
        .s_axi_ctrl_rvalid(rx_rvalid), .s_axi_ctrl_rready(1'b1), .s_axi_ctrl_rdata(rx_rdata), .s_axi_ctrl_rresp(),
        .irq(),
        .lrclk_out(lrclk), .sclk_out(sclk), .sdata_0_in(sdata_to_rx),
        .m_axis_aud_tdata(rx_tdata), .m_axis_aud_tid(rx_tid),
        .m_axis_aud_tvalid(rx_tvalid), .m_axis_aud_tready(rx_tready)
    );

    `TX_MOD u_tx (
        .s_axi_ctrl_aclk(aclk), .s_axi_ctrl_aresetn(aresetn),
        .aud_mclk(mclk), .aud_mrst(mrst),
        .s_axis_aud_aclk(aclk), .s_axis_aud_aresetn(aresetn),
        .s_axi_ctrl_awvalid(tx_awvalid), .s_axi_ctrl_awready(tx_awready), .s_axi_ctrl_awaddr(tx_awaddr),
        .s_axi_ctrl_wvalid(tx_wvalid),   .s_axi_ctrl_wready(tx_wready),   .s_axi_ctrl_wdata(tx_wdata),
        .s_axi_ctrl_bvalid(tx_bvalid),   .s_axi_ctrl_bready(1'b1),        .s_axi_ctrl_bresp(tx_bresp),
        .s_axi_ctrl_arvalid(1'b0), .s_axi_ctrl_arready(), .s_axi_ctrl_araddr(8'h0),
        .s_axi_ctrl_rvalid(), .s_axi_ctrl_rready(1'b1), .s_axi_ctrl_rdata(), .s_axi_ctrl_rresp(),
        .irq(),
        .lrclk_in(lrclk), .sclk_in(sclk), .sdata_0_out(sdata_from_tx),
        .s_axis_aud_tdata(tx_tdata), .s_axis_aud_tid(tx_tid),
        .s_axis_aud_tvalid(tx_tvalid), .s_axis_aud_tready(tx_tready)
    );

    // ---------------- Device under test between the IPs ----------------
    generate
        if (MODE == 0) begin : g_direct
            assign tx_tdata  = rx_tdata;
            assign tx_tid    = rx_tid;
            assign tx_tvalid = rx_tvalid;
            assign rx_tready = tx_tready;
        end else begin : g_dut
            // MODE 1 and MODE 2 use the same (fixed) module; MODE 1 additionally forces the TID that is
            // delivered to the transmitter to 0 to reproduce what the original wrapper did (it had no TID
            // port, so Vivado left s_axis_aud_tid unconnected = 0). MODE 1 is expected to FAIL.
            aud_distortion_wrap u_dut (
                .clk(aclk), .nreset(aresetn),
                .axis_rx_tdata(rx_tdata), .axis_rx_tid(rx_tid),
                .axis_rx_tvalid(rx_tvalid), .axis_rx_tready(rx_tready),
                .axis_tx_tdata(tx_tdata), .axis_tx_tid(dut_tid_out),
                .axis_tx_tvalid(tx_tvalid), .axis_tx_tready(tx_tready)
            );
            assign tx_tid = (MODE == 1) ? 3'd0 : dut_tid_out;
        end
    endgenerate

    // ---------------- Codec ADC model (drives sdata_to_rx) ----------------
    // I2S: data changes on SCLK falling edge, MSB appears 1 SCLK after the LRCLK edge.
    // Slot = 32 SCLKs, 24-bit sample left justified.
    localparam real PI = 3.14159265358979;
    integer adc_L [0:N_FRAMES+MAX_LAG+64];
    integer adc_R [0:N_FRAMES+MAX_LAG+64];
    initial begin
        for (int n = 0; n < N_FRAMES+MAX_LAG+65; n++) begin
            adc_L[n] = $rtoi(0.9 * 8388607.0 * $sin(2.0*PI*1000.0*n/48000.0));
            adc_R[n] = $rtoi(0.3 * 8388607.0 * $sin(2.0*PI*2000.0*n/48000.0));
        end
    end

    // Slot = 24 SCLKs (C_DWIDTH=24, C_32BIT_LR=0) -> LRCLK = SCLK/48.
    // Standard I2S: LRCLK edge is launched on a SCLK falling edge together with the LSB of the previous
    // word; the MSB of the new word follows on the next falling edge.
    logic        lr_p = 1'b0, adc_chg = 1'b0;
    int          adc_pos = 0, adc_frame = 0;
    logic [23:0] adc_word = '0;
    logic        adc_run = 0;
    always @(posedge sclk) begin
        adc_chg <= (lrclk !== lr_p);
        lr_p    <= lrclk;
    end
    always @(negedge sclk) begin
        if (!adc_run) begin
            sdata_to_rx <= 1'b0;
        end else begin
            if (adc_chg) begin                         // lrclk changed at the previous falling edge
                adc_pos = 0;
                if (lrclk == 1'b0) adc_word = adc_L[adc_frame][23:0];      // new LEFT word
                else begin adc_word = adc_R[adc_frame][23:0]; adc_frame++; end
            end
            sdata_to_rx <= (adc_pos < 24) ? adc_word[23 - adc_pos] : 1'b0;
            adc_pos++;
        end
    end

    // ---------------- Codec DAC model (decodes sdata_from_tx) ----------------
    logic        lr_q = 1'b0, dac_ch = 1'b0;
    int          dac_valid = 0;
    logic [23:0] dac_sr = '0;
    int          dac_L [$];
    int          dac_R [$];
    always @(posedge sclk) begin
        lr_q <= lrclk;
        if (lrclk !== lr_q) begin
            // this rising edge samples the LSB of the word that is ending
            if (dac_valid) begin
                if (dac_ch == 1'b0) dac_L.push_back($signed({dac_sr[22:0], sdata_from_tx}));
                else                dac_R.push_back($signed({dac_sr[22:0], sdata_from_tx}));
            end
            dac_valid = 1;
            dac_ch <= lrclk;
            dac_sr <= '0;
        end else begin
            dac_sr <= {dac_sr[22:0], sdata_from_tx};
        end
    end

    // ---------------- AXIS monitors ----------------
    int rx_n = 0, tx_n = 0;
    always @(posedge aclk) if (aresetn) begin
        if (rx_tvalid && rx_tready) begin
            if (rx_n < 4 || (rx_n >= 200 && rx_n < 208))
                $display("[%0t] RX AXIS #%0d: tdata=%08h tid=%0d", $time, rx_n, rx_tdata, rx_tid);
            rx_n++;
        end
        if (tx_tvalid && tx_tready) begin
            if (tx_n < 4 || (tx_n >= 200 && tx_n < 208))
                $display("[%0t] TX AXIS #%0d: tdata=%08h tid=%0d", $time, tx_n, tx_tdata, tx_tid);
            tx_n++;
        end
    end

    // ---------------- Bring-up sequence (mirrors sw/app/i2s.c) ----------------
    initial begin
        #50 aresetn = 1'b0; mrst = 1'b1;          // proper reset pulse (events, not just initial values)
        repeat (100) @(posedge mclk);
        aresetn = 1'b1; mrst = 1'b0;
        repeat (200) @(posedge aclk);
        axi_wr_rx(8'h20, 32'd2);       // SCLK out div: 12.288 MHz / (2*48k*24) / 2 = 2
        axi_wr_rx(8'h30, 32'd1);       // CH01 mux = XI2S_RX_CHMUX_XI2S_01 (1; 0 = disabled)
        axi_wr_tx(8'h30, 32'd1);       // CH01 mux = XI2S_TX_CHMUX_AXIS_01 (1; 0 = disabled)
        axi_wr_tx(8'h08, 32'd1);       // TX enable
        axi_wr_rx(8'h08, 32'd1);       // RX enable
        // let the first LR clock edges pass, then start the ADC model on a clean frame
        repeat (200) @(posedge sclk);
        @(negedge lrclk);
        @(posedge sclk);
        adc_run = 1'b1;
        axi_rd_rx(8'h04); axi_rd_rx(8'h08); axi_rd_rx(8'h20); axi_rd_rx(8'h30); axi_rd_rx(8'h14);
    end

    // ---------------- Check ----------------
    function automatic int clip(input int s);
        if (s >  THRESH) return  THRESH;
        if (s < -THRESH) return -THRESH;
        return s;
    endfunction

    // Wait for N_FRAMES stereo frames to leave the DAC, then compare.
    initial begin
        int nL, nR, lag, ok, tot, best_ok, best_lag, best_tot, nz, k;
        int lag_c [2];
        bit pass = 1;
        wait (adc_run);
        // 48 kHz => 20.83 us per frame; give plenty of margin
        #((N_FRAMES + MAX_LAG) * 15700 + 400000);   // ns
        nL = dac_L.size(); nR = dac_R.size();
        $display("-----------------------------------------------------------------");
        $display("MODE=%0d : RX AXIS transfers=%0d, TX AXIS transfers=%0d", MODE, rx_n, tx_n);
        $display("DAC frames decoded: L=%0d R=%0d", nL, nR);
        nz = 0;
        for (int i = 0; i < nL; i++) if (dac_L[i] != 0) nz++;
        $display("non-zero L samples at DAC: %0d / %0d", nz, nL);
        for (int i = 100; i < 106 && i < nL && i < nR; i++)
            $display("  DAC frame %0d : L=%0d R=%0d   (stimulus frame %0d: L=%0d R=%0d)", i, dac_L[i], dac_R[i], i-2, adc_L[i-2], adc_R[i-2]);

        // Per-channel alignment search. The two FIFOs (RX + TX, 128 deep) add a constant latency,
        // so for each channel find the constant lag (in frames) at which output == f(input).
        for (int c = 0; c < 2; c++) begin
            best_ok = -1; best_lag = 0; tot = 0;
            for (lag = -4; lag <= MAX_LAG; lag++) begin
                ok = 0; tot = 0;
                for (int i = ((lag > 0) ? lag : 0) + 10; i < ((c == 0) ? nL : nR); i++) begin
                    k = i - lag;
                    if (k >= 0 && k <= N_FRAMES + MAX_LAG) begin
                        tot++;
                        if (c == 0) begin
                            if (dac_L[i] == ((MODE == 0) ? adc_L[k] : clip(adc_L[k]))) ok++;
                        end else begin
                            if (dac_R[i] == ((MODE == 0) ? adc_R[k] : clip(adc_R[k]))) ok++;
                        end
                    end
                end
                if (ok > best_ok) begin best_ok = ok; best_lag = lag; best_tot = tot; end
            end
            $display("channel %s : best lag = %0d frames, %0d / %0d samples match (%s)",
                     (c == 0) ? "LEFT " : "RIGHT", best_lag, best_ok, best_tot,
                     (MODE == 0) ? "pass-through" : "hard clip @ +/-0x200000");
            if (best_tot == 0 || best_ok != best_tot) pass = 0;
            lag_c[c] = best_lag;
        end
        if (lag_c[0] - lag_c[1] > 1 || lag_c[1] - lag_c[0] > 1) begin
            $display("L/R lag mismatch (%0d vs %0d): channels are not aligned/swapped", lag_c[0], lag_c[1]);
            pass = 0;
        end
        if (pass) $display("RESULT: PASS");
        else      $display("RESULT: FAIL");
        $display("-----------------------------------------------------------------");
        $finish;
    end

endmodule
