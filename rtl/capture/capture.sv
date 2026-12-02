// -----------------------------------------------------------------------------
// aud_capture : records the dry (chain input) and wet (chain output) audio for the PS
//
// Two taps watch AXI4-Stream handshakes and copy each beat's sample and channel into a FIFO.
// They never stall the audio: when a FIFO is full the sample is dropped and an overflow flag
// is set. The PS drains the FIFOs over AXI-Lite (sw/app/capture.c) and stores the recording
// in DDR, from where the PC fetches it over JTAG and writes WAV files.
//
// Registers (32 bit):
//   0x00 CTRL      RW  [0] enable taps   [1] clear FIFOs and overflow flags (write 1, self-clearing)
//   0x04 STATUS    R   [0] dry overflow  [1] wet overflow
//   0x08 DRY_DATA  R   pops one entry: [31] valid, [24] channel (0 L, 1 R), [23:0] sample
//   0x0C WET_DATA  R   same for the wet stream; reading an empty FIFO returns valid = 0
//   0x10 DRY_LEVEL R   entries waiting
//   0x14 WET_LEVEL R
//   0x18 ID        R   0x4D464358 ("MFCX")
// -----------------------------------------------------------------------------
module aud_capture #(
    parameter int DEPTH = 4096,             // per stream: 85 ms of stereo at 48 kHz
    parameter int AW    = 12
)(
    input  logic          clk,
    input  logic          nreset,

    // taps
    input  logic [31:0]   dry_tdata,
    input  logic [2:0]    dry_tid,
    input  logic          dry_hs,           // tvalid && tready of the chain input
    input  logic [31:0]   wet_tdata,
    input  logic [2:0]    wet_tid,
    input  logic          wet_hs,           // tvalid && tready of the chain output

    // AXI4-Lite slave
    input  logic [AW-1:0] s_axi_awaddr,
    input  logic          s_axi_awvalid,
    output logic          s_axi_awready,
    input  logic [31:0]   s_axi_wdata,
    input  logic [3:0]    s_axi_wstrb,
    input  logic          s_axi_wvalid,
    output logic          s_axi_wready,
    output logic [1:0]    s_axi_bresp,
    output logic          s_axi_bvalid,
    input  logic          s_axi_bready,
    input  logic [AW-1:0] s_axi_araddr,
    input  logic          s_axi_arvalid,
    output logic          s_axi_arready,
    output logic [31:0]   s_axi_rdata,
    output logic [1:0]    s_axi_rresp,
    output logic          s_axi_rvalid,
    input  logic          s_axi_rready
);

    localparam int LW = $clog2(DEPTH) + 2;

    logic          enable, clear;
    logic [1:0]    overflow;
    logic [24:0]   dry_dout, wet_dout;
    logic          dry_valid, wet_valid, dry_full, wet_full, dry_pop, wet_pop;
    logic [LW-1:0] dry_level, wet_level;

    // ---------------- FIFOs ----------------
    aud_fifo_fwft #(.W(25), .DEPTH(DEPTH)) u_dry (
        .clk (clk), .nreset (nreset), .clear (clear),
        .wr_en (enable && dry_hs), .din ({dry_tid[0], dry_tdata[27:4]}), .full (dry_full),
        .rd_en (dry_pop), .dout (dry_dout), .valid (dry_valid), .level (dry_level)
    );

    aud_fifo_fwft #(.W(25), .DEPTH(DEPTH)) u_wet (
        .clk (clk), .nreset (nreset), .clear (clear),
        .wr_en (enable && wet_hs), .din ({wet_tid[0], wet_tdata[27:4]}), .full (wet_full),
        .rd_en (wet_pop), .dout (wet_dout), .valid (wet_valid), .level (wet_level)
    );

    // ---------------- AXI-Lite write ----------------
    logic wr_go;
    assign wr_go         = s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid;
    assign s_axi_awready = wr_go;
    assign s_axi_wready  = wr_go;
    assign s_axi_bresp   = 2'b00;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            s_axi_bvalid <= 1'b0;
            enable       <= 1'b0;
            clear        <= 1'b0;
            overflow     <= '0;
        end else begin
            clear <= 1'b0;
            if (wr_go) begin
                s_axi_bvalid <= 1'b1;
                if (s_axi_awaddr[4:2] == 3'd0 && s_axi_wstrb[0]) begin
                    enable <= s_axi_wdata[0];
                    clear  <= s_axi_wdata[1];
                end
            end else if (s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            if (clear) overflow <= '0;
            else begin
                if (enable && dry_hs && dry_full) overflow[0] <= 1'b1;
                if (enable && wet_hs && wet_full) overflow[1] <= 1'b1;
            end
        end
    end

    // ---------------- AXI-Lite read (data registers pop) ----------------
    logic rd_go;
    assign rd_go         = s_axi_arvalid && !s_axi_rvalid;
    assign s_axi_arready = !s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;
    assign dry_pop       = rd_go && s_axi_araddr[4:2] == 3'd2 && dry_valid;
    assign wet_pop       = rd_go && s_axi_araddr[4:2] == 3'd3 && wet_valid;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            s_axi_rvalid <= 1'b0;
            s_axi_rdata  <= '0;
        end else if (rd_go) begin
            s_axi_rvalid <= 1'b1;
            case (s_axi_araddr[4:2])
                3'd0:    s_axi_rdata <= {30'b0, 1'b0, enable};
                3'd1:    s_axi_rdata <= {30'b0, overflow};
                3'd2:    s_axi_rdata <= {dry_valid, 6'b0, dry_dout};
                3'd3:    s_axi_rdata <= {wet_valid, 6'b0, wet_dout};
                3'd4:    s_axi_rdata <= 32'(dry_level);
                3'd5:    s_axi_rdata <= 32'(wet_level);
                3'd6:    s_axi_rdata <= 32'h4D464358;
                default: s_axi_rdata <= '0;
            endcase
        end else if (s_axi_rready) begin
            s_axi_rvalid <= 1'b0;
        end
    end

endmodule
