// -----------------------------------------------------------------------------
// System testbench: codec model -> I2S RX IP -> [DUT] -> I2S TX IP -> codec model
//
// Uses the *real* Xilinx I2S Receiver / Transmitter IPs with the block-design configuration:
// C_DWIDTH = 24, C_32BIT_LR = 1 (32-bit slots, so LRCLK = 48 kHz with the driver's divider 2),
// 2 channels, RX = clock master, TX = slave.
//
//   MODE = 0 : RX -> TX direct (reference loopback)
//   MODE = 1 : RX -> aud_pedal_chain_wrap -> TX with TID forced to 0 (negative control: the
//              original distortion wrapper had no TID port). Expected result: FAIL
//   MODE = 2 : RX -> aud_pedal_chain_wrap -> TX
//   SWITCHES : slide-switch value for the chain (docs/switch_map.md)
//
// The bench has no audio model of the pedals. It checks the two ends independently:
//   A. ADC -> RX : the samples the receiver delivers equal the ADC stimulus (per channel)
//   B. TX -> DAC : the DAC decodes exactly the samples the chain handed to the transmitter
// and writes the chain's input and output beats to rx_beats.txt / tx_beats.txt, which
// matlab/run_system_check.m compares bit-exact with the MATLAB model (C. RX -> TX).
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
    parameter int SWITCHES  = 8'h00,
    parameter int N_FRAMES  = 400,
    parameter int MAX_LAG   = 120
);

    localparam logic [7:0] SW = SWITCHES;

    // ---------------- clocks / resets ----------------
    logic aclk  = 1'b0;                 // 100 MHz AXI / AXIS clock (pl_clk0)
    logic mclk  = 1'b0;                 // 12.288 MHz audio master clock
    logic aresetn = 1'b1;
    logic mrst    = 1'b0;
    always #5.0       aclk = ~aclk;
    always #40.690    mclk = ~mclk;

    // ---------------- AXI-Lite (one write master per IP) ----------------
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
    endtask
    task automatic axi_wr_tx(input [7:0] a, input [31:0] d);
        @(posedge aclk); tx_awaddr <= a; tx_awvalid <= 1; tx_wdata <= d; tx_wvalid <= 1;
        fork
            begin do @(posedge aclk); while (!tx_awready); tx_awvalid <= 0; end
            begin do @(posedge aclk); while (!tx_wready);  tx_wvalid  <= 0; end
        join
        do @(posedge aclk); while (!tx_bvalid);
    endtask

    // ---------------- I2S wires ----------------
    logic sclk, lrclk, sdata_from_tx;
    logic sdata_to_rx = 1'b0;

    // ---------------- AXI-Stream wires ----------------
    logic [31:0] rx_tdata, tx_tdata;
    logic [2:0]  rx_tid,   tx_tid;
    logic        rx_tvalid, rx_tready, tx_tvalid, tx_tready;
    logic [2:0]  dut_tid_out;

    // ---------------- Real IPs ----------------
    `RX_MOD u_rx (
        .s_axi_ctrl_aclk(aclk), .s_axi_ctrl_aresetn(aresetn),
        .aud_mclk(mclk), .aud_mrst(mrst),
        .m_axis_aud_aclk(aclk), .m_axis_aud_aresetn(aresetn),
        .s_axi_ctrl_awvalid(rx_awvalid), .s_axi_ctrl_awready(rx_awready), .s_axi_ctrl_awaddr(rx_awaddr),
        .s_axi_ctrl_wvalid(rx_wvalid),   .s_axi_ctrl_wready(rx_wready),   .s_axi_ctrl_wdata(rx_wdata),
        .s_axi_ctrl_bvalid(rx_bvalid),   .s_axi_ctrl_bready(1'b1),        .s_axi_ctrl_bresp(rx_bresp),
        .s_axi_ctrl_arvalid(1'b0), .s_axi_ctrl_arready(), .s_axi_ctrl_araddr(8'h0),
        .s_axi_ctrl_rvalid(), .s_axi_ctrl_rready(1'b1), .s_axi_ctrl_rdata(), .s_axi_ctrl_rresp(),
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
            aud_pedal_chain_wrap #(.DEBOUNCE_CYCLES(100)) u_dut (
                .clk(aclk), .nreset(aresetn),
                .PL_USER_SW(SW),
                .PL_USER_PB(4'b0),                    // gate stays at its reset state: on, default threshold
                .pedal_setting(),
                .s_axi_awaddr(12'h0), .s_axi_awvalid(1'b0), .s_axi_awready(),
                .s_axi_wdata(32'h0), .s_axi_wstrb(4'h0), .s_axi_wvalid(1'b0), .s_axi_wready(),
                .s_axi_bresp(), .s_axi_bvalid(), .s_axi_bready(1'b1),
                .s_axi_araddr(12'h0), .s_axi_arvalid(1'b0), .s_axi_arready(),
                .s_axi_rdata(), .s_axi_rresp(), .s_axi_rvalid(), .s_axi_rready(1'b1),
                .axis_rx_tdata(rx_tdata), .axis_rx_tid(rx_tid),
                .axis_rx_tvalid(rx_tvalid), .axis_rx_tready(rx_tready),
                .axis_tx_tdata(tx_tdata), .axis_tx_tid(dut_tid_out),
                .axis_tx_tvalid(tx_tvalid), .axis_tx_tready(tx_tready)
            );
            assign tx_tid = (MODE == 1) ? 3'd0 : dut_tid_out;
        end
    endgenerate

    // ---------------- Codec ADC model (drives sdata_to_rx) ----------------
    // I2S: the MSB follows one SCLK after the LRCLK edge, 24 data bits, rest of the slot zero.
    localparam real PI = 3.14159265358979;
    integer adc_L [0:N_FRAMES+MAX_LAG+64];
    integer adc_R [0:N_FRAMES+MAX_LAG+64];
    initial begin
        for (int n = 0; n < N_FRAMES+MAX_LAG+65; n++) begin
            adc_L[n] = $rtoi(0.9 * 8388607.0 * $sin(2.0*PI*997.0*n/48000.0));
            adc_R[n] = $rtoi(0.3 * 8388607.0 * $sin(2.0*PI*2531.0*n/48000.0));
        end
    end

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
    // Counts SCLK rising edges from the LRCLK change: edge 0 still belongs to the previous slot,
    // edges 1..24 carry MSB..LSB of the new word (I2S, any slot length >= 25 SCLKs).
    logic        lr_q = 1'b0, dac_ch = 1'b0;
    int          dac_pos = 99;
    logic [23:0] dac_sr = '0;
    int          dac_L [$];
    int          dac_R [$];
    always @(posedge sclk) begin
        lr_q <= lrclk;
        if (lrclk !== lr_q) begin
            dac_pos = 0;
            dac_ch <= lrclk;
        end else if (dac_pos < 99) begin
            dac_pos++;
            if (dac_pos <= 24) dac_sr = {dac_sr[22:0], sdata_from_tx};
            if (dac_pos == 24) begin
                if (dac_ch == 1'b0) dac_L.push_back($signed(dac_sr));
                else                dac_R.push_back($signed(dac_sr));
            end
        end
    end

    // ---------------- AXIS recorders ----------------
    int rx_L [$], rx_R [$], tx_L [$], tx_R [$];
    int fd_rx, fd_tx;
    initial begin
        fd_rx = $fopen("rx_beats.txt", "w");
        fd_tx = $fopen("tx_beats.txt", "w");
    end
    always @(posedge aclk) if (aresetn) begin
        if (rx_tvalid && rx_tready) begin
            $fdisplay(fd_rx, "%08h %0h", rx_tdata, rx_tid);
            if (rx_tid == 0) rx_L.push_back($signed(rx_tdata[27:4]));
            else             rx_R.push_back($signed(rx_tdata[27:4]));
        end
        if (tx_tvalid && tx_tready) begin
            $fdisplay(fd_tx, "%08h %0h", tx_tdata, tx_tid);
            if (tx_tid == 0) tx_L.push_back($signed(tx_tdata[27:4]));
            else             tx_R.push_back($signed(tx_tdata[27:4]));
        end
    end

    // ---------------- Bring-up sequence (mirrors sw/app/i2s.c) ----------------
    initial begin
        #50 aresetn = 1'b0; mrst = 1'b1;
        repeat (100) @(posedge mclk);
        aresetn = 1'b1; mrst = 1'b0;
        repeat (200) @(posedge aclk);
        axi_wr_rx(8'h20, 32'd2);       // XI2s_Rx_SetSclkOutDiv(12.288 MHz, 48 kHz): 12.288M/(2*48k*32)/2 = 2
        axi_wr_rx(8'h30, 32'd1);       // CH01 mux = XI2S_RX_CHMUX_XI2S_01 (0 = disabled)
        axi_wr_tx(8'h30, 32'd1);       // CH01 mux = XI2S_TX_CHMUX_AXIS_01
        axi_wr_tx(8'h08, 32'd1);       // TX enable
        axi_wr_rx(8'h08, 32'd1);       // RX enable
        repeat (200) @(posedge sclk);
        @(negedge lrclk);
        @(posedge sclk);
        adc_run = 1'b1;
    end

    // ---------------- frame rate ----------------
    realtime t_lr0, t_lr1;
    initial begin
        wait (adc_run);
        @(negedge lrclk) t_lr0 = $realtime;
        repeat (10) @(negedge lrclk);
        t_lr1 = $realtime;
    end

    // ---------------- checks ----------------
    // best constant lag: got[i] == ref[i - lag] for every compared i >= skip
    task automatic match(input int got[$], input int ref_[$], input int lo, input int hi,
                         input int skip, output int best_lag, output int best_ok, output int best_tot);
        int ok, tot, k;
        best_ok = -1; best_lag = 0; best_tot = 0;
        for (int lag = lo; lag <= hi; lag++) begin
            ok = 0; tot = 0;
            for (int i = skip + ((lag > 0) ? lag : 0); i < got.size(); i++) begin
                k = i - lag;
                if (k >= 0 && k < ref_.size()) begin
                    tot++;
                    if (got[i] == ref_[k]) ok++;
                end
            end
            if (tot > 0 && (best_ok < 0 || (tot - ok) < (best_tot - best_ok))) begin
                best_ok = ok; best_lag = lag; best_tot = tot;
            end
        end
    endtask

    initial begin
        automatic int lag, ok, tot;
        int  adcL[$], adcR[$];
        automatic bit pass = 1;
        wait (adc_run);
        #((N_FRAMES + MAX_LAG) * 20834 + 200000);   // ns, 20.83 us per frame at 48 kHz
        $fclose(fd_rx);
        $fclose(fd_tx);
        for (int n = 0; n < N_FRAMES + MAX_LAG + 65; n++) begin
            adcL.push_back(adc_L[n]);
            adcR.push_back(adc_R[n]);
        end
        $display("-----------------------------------------------------------------");
        $display("MODE=%0d SWITCHES=%08b  LRCLK = %.2f kHz", MODE, SW, 10.0e6 / (t_lr1 - t_lr0));
        $display("AXIS beats: RX %0d (L %0d R %0d), TX %0d (L %0d R %0d); DAC words L %0d R %0d",
                 rx_L.size() + rx_R.size(), rx_L.size(), rx_R.size(),
                 tx_L.size() + tx_R.size(), tx_L.size(), tx_R.size(), dac_L.size(), dac_R.size());

        match(rx_L, adcL, -4, 8, 4, lag, ok, tot);
        $display("A. ADC -> RX  left : lag %0d, %0d / %0d match", lag, ok, tot);
        if (tot < N_FRAMES / 2 || ok != tot) pass = 0;
        match(rx_R, adcR, -4, 8, 4, lag, ok, tot);
        $display("A. ADC -> RX  right: lag %0d, %0d / %0d match", lag, ok, tot);
        if (tot < N_FRAMES / 2 || ok != tot) pass = 0;

        match(dac_L, tx_L, 0, MAX_LAG, 0, lag, ok, tot);
        $display("B. TX -> DAC  left : lag %0d, %0d / %0d match", lag, ok, tot);
        if (tot < N_FRAMES / 2 || ok != tot) pass = 0;
        match(dac_R, tx_R, 0, MAX_LAG, 0, lag, ok, tot);
        $display("B. TX -> DAC  right: lag %0d, %0d / %0d match", lag, ok, tot);
        if (tot < N_FRAMES / 2 || ok != tot) pass = 0;

        if (MODE == 0 && (tx_L != rx_L || tx_R != rx_R)) pass = 0;
        if (pass) $display("RESULT: PASS");
        else      $display("RESULT: FAIL");
        $display("C. RX -> TX through the chain: run matlab/run_system_check.m on rx_beats.txt / tx_beats.txt");
        $display("-----------------------------------------------------------------");
        $finish;
    end

endmodule
