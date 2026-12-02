// -----------------------------------------------------------------------------
// tb_capture : self-checking unit test of aud_capture (taps + FIFOs + AXI-Lite)
//
//  1. disabled taps record nothing
//  2. random dry/wet beats (often in the same clock) are read back in order, with channel
//     and sample intact, while the reader drains concurrently
//  3. with nobody reading, a full FIFO drops further beats and sets its overflow flag;
//     the kept beats are the first DEPTH + 1 ones (RAM + output register); clear resets FIFO and flags
// Run: scripts/sim_capture.bat
// -----------------------------------------------------------------------------
module tb_capture;

timeunit 1ns;
timeprecision 1ps;

localparam int DEPTH = 64;

logic        clk = 1'b0, nreset = 1'b0;
logic [31:0] dry_tdata = '0, wet_tdata = '0;
logic [2:0]  dry_tid = '0,   wet_tid = '0;
logic        dry_hs = 1'b0,  wet_hs = 1'b0;

logic [11:0] awaddr = '0, araddr = '0;
logic        awvalid = 0, wvalid = 0, bready = 1, arvalid = 0, rready = 1;
logic [31:0] wdata = '0;
logic        awready, wready, bvalid, arready, rvalid;
logic [1:0]  bresp, rresp;
logic [31:0] rdata;

aud_capture #(.DEPTH(DEPTH), .AW(12)) dut (
    .clk (clk), .nreset (nreset),
    .dry_tdata (dry_tdata), .dry_tid (dry_tid), .dry_hs (dry_hs),
    .wet_tdata (wet_tdata), .wet_tid (wet_tid), .wet_hs (wet_hs),
    .s_axi_awaddr (awaddr), .s_axi_awvalid (awvalid), .s_axi_awready (awready),
    .s_axi_wdata (wdata), .s_axi_wstrb (4'hF), .s_axi_wvalid (wvalid), .s_axi_wready (wready),
    .s_axi_bresp (bresp), .s_axi_bvalid (bvalid), .s_axi_bready (bready),
    .s_axi_araddr (araddr), .s_axi_arvalid (arvalid), .s_axi_arready (arready),
    .s_axi_rdata (rdata), .s_axi_rresp (rresp), .s_axi_rvalid (rvalid), .s_axi_rready (rready)
);

initial forever #5 clk = ~clk;

int errors = 0;

task automatic axi_write(input logic [11:0] a, input logic [31:0] d);
    @(posedge clk);
    awaddr <= a; awvalid <= 1; wdata <= d; wvalid <= 1;
    do @(posedge clk); while (!(awready && wready));
    awvalid <= 0; wvalid <= 0;
    do @(posedge clk); while (!bvalid);
endtask

task automatic axi_read(input logic [11:0] a, output logic [31:0] d);
    @(posedge clk);
    araddr <= a; arvalid <= 1;
    do @(posedge clk); while (!arready);
    arvalid <= 0;
    while (!rvalid) @(posedge clk);
    d = rdata;
endtask

// expected entries per stream
logic [24:0] exp_q [2][$];
int          n_pushed [2], n_read [2];

task automatic push(input int s, input logic ch, input logic [23:0] smp);
    if (s == 0) begin dry_tdata <= {4'hA, smp, 4'h5}; dry_tid <= {2'b0, ch}; dry_hs <= 1; end
    else        begin wet_tdata <= {4'hA, smp, 4'h5}; wet_tid <= {2'b0, ch}; wet_hs <= 1; end
endtask

// random beats on both streams for `cycles` clocks; record what should be captured
task automatic stream(input int cycles, input bit record);
    for (int c = 0; c < cycles; c++) begin
        logic [23:0] a, b;
        logic        ca, cb;
        bit          da, db;
        a = $urandom; b = $urandom; ca = $urandom; cb = $urandom;
        da = ($urandom_range(15, 0) == 0); db = ($urandom_range(15, 0) == 0);   // reader keeps up
        dry_hs <= 0; wet_hs <= 0;
        if (da) begin push(0, ca, a); if (record) exp_q[0].push_back({ca, a}); n_pushed[0]++; end
        if (db) begin push(1, cb, b); if (record) exp_q[1].push_back({cb, b}); n_pushed[1]++; end
        @(posedge clk);
    end
    dry_hs <= 0; wet_hs <= 0;
endtask

// reader: drains both data registers and compares
bit reader_on = 0;
initial begin
    logic [31:0] d;
    logic [24:0] e;
    forever begin
        @(posedge clk);
        if (!reader_on) continue;
        for (int s = 0; s < 2; s++) begin
            axi_read(s == 0 ? 12'h008 : 12'h00C, d);
            if (d[31]) begin
                n_read[s]++;
                if (exp_q[s].size() == 0) begin
                    $display("ERROR: stream %0d returned an entry nobody wrote: %h", s, d);
                    errors++;
                end else begin
                    e = exp_q[s].pop_front();
                    if (d[24:0] !== e) begin
                        $display("ERROR: stream %0d entry %0d: got %h expected %h", s, n_read[s], d[24:0], e);
                        errors++;
                    end
                end
            end
        end
    end
end

initial begin
    logic [31:0] d;
    repeat (5) @(posedge clk);
    nreset <= 1;
    repeat (5) @(posedge clk);

    axi_read(12'h018, d);
    if (d !== 32'h4D464358) begin $display("ERROR: ID %h", d); errors++; end

    // 1. disabled: nothing recorded
    stream(200, 0);
    axi_read(12'h010, d); if (d != 0) begin $display("ERROR: disabled tap recorded %0d", d); errors++; end

    // 2. enabled, concurrent reader
    axi_write(12'h000, 32'h3);          // enable + clear
    reader_on = 1;
    stream(20000, 1);
    repeat (200) @(posedge clk);
    reader_on = 0;
    repeat (20) @(posedge clk);
    if (exp_q[0].size() != 0 || exp_q[1].size() != 0) begin
        $display("ERROR: %0d / %0d entries not read back", exp_q[0].size(), exp_q[1].size());
        errors++;
    end
    axi_read(12'h004, d);
    if (d[1:0] != 0) begin $display("ERROR: overflow with a reader running: %b", d[1:0]); errors++; end
    $display("phase 2: dry %0d, wet %0d entries read back in order", n_read[0], n_read[1]);

    // 3. overflow: no reader, more than DEPTH beats
    exp_q[0].delete(); exp_q[1].delete();
    axi_write(12'h000, 32'h3);
    for (int i = 0; i < 3 * DEPTH; i++) begin
        dry_hs <= 0; wet_hs <= 0;
        push(0, i[0], 24'(i)); push(1, ~i[0], 24'(1000 + i));
        if (i < DEPTH + 1) begin exp_q[0].push_back({i[0], 24'(i)}); exp_q[1].push_back({~i[0], 24'(1000 + i)}); end
        @(posedge clk);
    end
    dry_hs <= 0; wet_hs <= 0;
    @(posedge clk);
    axi_read(12'h004, d);
    if (d[1:0] != 2'b11) begin $display("ERROR: overflow flags %b, expected 11", d[1:0]); errors++; end
    axi_read(12'h010, d);
    if (d != DEPTH + 1) begin $display("ERROR: dry level %0d, expected %0d", d, DEPTH + 1); errors++; end
    n_read = '{0, 0};
    reader_on = 1;
    repeat (8 * DEPTH) @(posedge clk);
    reader_on = 0;
    repeat (20) @(posedge clk);
    if (n_read[0] != DEPTH + 1 || n_read[1] != DEPTH + 1 || exp_q[0].size() || exp_q[1].size()) begin
        $display("ERROR: after overflow read %0d / %0d entries", n_read[0], n_read[1]);
        errors++;
    end
    axi_write(12'h000, 32'h2);          // clear, disable
    axi_read(12'h004, d);
    if (d[1:0] != 0) begin $display("ERROR: clear did not reset overflow"); errors++; end

    $display("tb_capture: %0d errors", errors);
    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL");
    $finish;
end

endmodule
