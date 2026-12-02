// -----------------------------------------------------------------------------
// tb_pedal_vectors : file-driven testbench of aud_pedal_chain for MATLAB-in-the-loop checking
//
// MATLAB (matlab/run_rtl_check.m) writes the stimulus, runs this bench in xsim, reads the
// response and compares it bit-exact with its reference model (matlab/model/pm_chain.m).
// The bench itself has no audio model; it only drives, records and checks AXI4-Stream rules.
//
// Stimulus file (+STIM=<file>, hex/decimal text):
//     <number of segments>
//     <switch value hex> <gate hex> <number of beats>   one header per segment, then its beats
//         gate = {on, sel[1:0]}: noise gate on/off and threshold select (set with the buttons)
//     <tdata hex> <tid hex>
// Response file (+RESP=<file>):
//     <segment index> <tdata hex> <tid hex>          one line per output beat
//     DONE <beats in> <beats out> <protocol errors>
//
// Each segment: switches -> 00 and gate off (all pedals bypassed, so their state is cleared),
// wait, gate + switches -> segment values (buttons pressed as needed), wait, stream the beats with random input gaps and random output
// back-pressure, wait until every beat has come out. Every segment therefore starts from zero
// state, which is what the model assumes.
// -----------------------------------------------------------------------------
module tb_pedal_vectors;

timeunit 1ns;
timeprecision 1ps;

localparam int DEB    = 16;             // debounce cycles (short for simulation)
localparam int SETTLE = DEB + 40;       // synchroniser + debounce + bypass switch + core sync

logic        clk = 1'b0, nreset = 1'b0;
logic [7:0]  sw = '0;
logic [3:0]  btn = '0;
logic [15:0] status;
logic [31:0] axis_rx_tdata  = '0;
logic [2:0]  axis_rx_tid    = '0;
logic        axis_rx_tvalid = 1'b0;
logic        axis_rx_tready;
logic [31:0] axis_tx_tdata;
logic [2:0]  axis_tx_tid;
logic        axis_tx_tvalid;
logic        axis_tx_tready = 1'b1;

aud_pedal_chain #(.DEBOUNCE_CYCLES(DEB)) dut (.*);

initial forever #5 clk = ~clk;          // 100 MHz

string stim_file = "stim.txt";
string resp_file = "resp.txt";
int    seed      = 1;
int    fd_in, fd_out;
int    seg = -1, n_in = 0, n_out = 0, proto_err = 0;
bit    done = 1'b0;

// random output back-pressure, ready low ~30 % of the time
always @(posedge clk) begin
    if (!nreset) axis_tx_tready <= 1'b1;
    else         axis_tx_tready <= ($urandom_range(9, 0) >= 3);
end

// ---------------- buttons ----------------
task automatic press(input int b);
    btn[b] <= 1'b1;
    repeat (DEB + 10) @(posedge clk);
    btn[b] <= 1'b0;
    repeat (DEB + 10) @(posedge clk);
endtask

task automatic set_gate(input bit on, input logic [1:0] sel);
    while (dut.u_buttons.gate_sel !== sel) press(1);
    if (dut.u_buttons.gate_enable !== on) press(0);
endtask

// ---------------- stimulus ----------------
task automatic send_beat(input logic [31:0] d, input logic [2:0] id);
    repeat ($urandom_range(3, 0)) begin
        axis_rx_tvalid <= 1'b0;
        @(posedge clk);
    end
    axis_rx_tdata  <= d;
    axis_rx_tid    <= id;
    axis_rx_tvalid <= 1'b1;
    do @(posedge clk); while (!axis_rx_tready);
    axis_rx_tvalid <= 1'b0;
    n_in++;
endtask

initial begin : main
    int          nseg, nbeats, rc;
    logic [31:0] swv, gatev, d;
    logic [31:0] id;
    longint      t0;
    int          dummy;

    dummy = $value$plusargs("STIM=%s", stim_file);
    dummy = $value$plusargs("RESP=%s", resp_file);
    dummy = $value$plusargs("SEED=%d", seed);
    dummy = $urandom(seed);             // seeds this thread's generator

    fd_in  = $fopen(stim_file, "r");
    fd_out = $fopen(resp_file, "w");
    if (fd_in == 0 || fd_out == 0) begin
        $display("ERROR: cannot open %s or %s", stim_file, resp_file);
        $finish;
    end

    repeat (10) @(posedge clk);
    nreset <= 1'b1;
    repeat (10) @(posedge clk);

    rc = $fscanf(fd_in, "%d", nseg);
    for (int s = 0; s < nseg; s++) begin
        rc = $fscanf(fd_in, "%h %h %d", swv, gatev, nbeats);
        sw <= 8'h00;
        set_gate(1'b0, dut.u_buttons.gate_sel);
        repeat (SETTLE) @(posedge clk);
        set_gate(gatev[2], gatev[1:0]);
        sw  <= swv[7:0];
        seg  = s;
        repeat (SETTLE) @(posedge clk);
        for (int b = 0; b < nbeats; b++) begin
            rc = $fscanf(fd_in, "%h %h", d, id);
            send_beat(d, id[2:0]);
        end
        t0 = $time;
        while (n_out < n_in) begin
            @(posedge clk);
            if ($time - t0 > 1_000_000) begin
                $display("ERROR: segment %0d timed out, %0d in / %0d out", s, n_in, n_out);
                proto_err++;
                break;
            end
        end
        if (s % 32 == 0) $display("[%0t] segment %0d / %0d done", $time, s, nseg);
    end

    repeat (20) @(posedge clk);
    $fdisplay(fd_out, "DONE %0d %0d %0d", n_in, n_out, proto_err);
    $fclose(fd_out);
    $fclose(fd_in);
    $display("DONE %0d beats in, %0d out, %0d protocol errors", n_in, n_out, proto_err);
    $finish;
end

// ---------------- recorder ----------------
always @(posedge clk) begin
    if (nreset && axis_tx_tvalid && axis_tx_tready) begin
        $fdisplay(fd_out, "%0d %08h %0h", seg, axis_tx_tdata, axis_tx_tid);
        n_out++;
        if ($isunknown({axis_tx_tdata, axis_tx_tid})) begin
            $display("ERROR: X on output beat %0d", n_out);
            proto_err++;
        end
    end
end

// ---------------- AXI4-Stream rule: TVALID/TDATA/TID stable until accepted ----------------
logic [31:0] hold_d = '0;
logic [2:0]  hold_t = '0;
logic        holding = 1'b0;
always @(posedge clk) begin
    if (nreset) begin
        if (holding && !(axis_tx_tvalid && axis_tx_tdata === hold_d && axis_tx_tid === hold_t)) begin
            $display("ERROR: output changed while stalled at beat %0d", n_out);
            proto_err++;
        end
        holding <= axis_tx_tvalid && !axis_tx_tready;
        hold_d  <= axis_tx_tdata;
        hold_t  <= axis_tx_tid;
    end
end

endmodule
