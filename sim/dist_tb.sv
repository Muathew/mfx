// -----------------------------------------------------------------------------
// Unit testbench for aud_distortion (AXI4-Stream in -> hard clipper -> AXI4-Stream out)
//
//  * data  : replays sim/stimuli/input_signal.txt (32-bit words: meta | 24-bit sample | preamble)
//  * tid   : alternates 0 (left) / 1 (right) so TID pass-through is checked
//  * stress: random gaps on the input (tvalid) and random back-pressure on the output (tready)
//            so the full AXI4-Stream handshake of the register slice is exercised
//  * check : every output word (tdata and tid) is compared against a reference model, in order
// -----------------------------------------------------------------------------
module test_distortion;

timeunit 1ns;
timeprecision 100ps;

localparam logic signed [23:0] THRESH = 24'sh200000;

logic        clk = 1'b0, nreset = 1'b0;
logic [31:0] axis_rx_tdata  = '0;
logic [2:0]  axis_rx_tid    = '0;
logic        axis_rx_tvalid = 1'b0;
logic        axis_rx_tready;
logic [31:0] axis_tx_tdata;
logic [2:0]  axis_tx_tid;
logic        axis_tx_tvalid;
logic        axis_tx_tready = 1'b1;

aud_distortion DUT0 (.*);

// 100 MHz clock
initial forever #5ns clk = ~clk;

// Reset: release synchronously after 10 clocks
initial begin
    repeat (10) @(posedge clk);
    nreset <= 1'b1;
end

// Handy signed views for the waveform viewer (set to analog / signed decimal)
wire signed [23:0] in_s  = axis_rx_tdata[27:4];
wire signed [23:0] out_s = axis_tx_tdata[27:4];

// Reference model: same slicing as the DUT
function automatic logic [31:0] model(input logic [31:0] w);
    logic signed [23:0] s, c;
    s = w[27:4];
    if      (s >  THRESH) c =  THRESH;
    else if (s < -THRESH) c = -THRESH;
    else                  c =  s;
    return {w[31:28], c, w[3:0]};
endfunction

logic [31:0] exp_d_q[$];
logic [2:0]  exp_t_q[$];

integer fd, fo, rc, errors = 0, n_in = 0, n_out = 0, n_clipped = 0;
logic [31:0] word;
logic [2:0]  tid_next = '0;

// Random output back-pressure (ready low ~40 % of the time) after reset
always @(posedge clk) begin
    if (!nreset) axis_tx_tready <= 1'b1;
    else         axis_tx_tready <= ($urandom_range(9, 0) >= 4);
end

// ---------------- Stimulus ----------------
initial begin
    @(posedge nreset);
    fd = $fopen("D:/fpga/mfx/sim/stimuli/input_signal.txt", "r");
    if (!fd) begin
        $error("Could not open input file");
        $finish;
    end
    fo = $fopen("./output_signal.txt", "w");

    @(posedge clk);
    while ($fscanf(fd, "%b", word) == 1) begin
        // random gap between input samples (0..3 idle cycles)
        repeat ($urandom_range(3, 0)) begin
            axis_rx_tvalid <= 1'b0;
            @(posedge clk);
        end
        axis_rx_tdata  <= word;
        axis_rx_tid    <= tid_next;
        axis_rx_tvalid <= 1'b1;
        // hold until a clock edge where tready was high (= transfer happened)
        do @(posedge clk); while (!axis_rx_tready);
        exp_d_q.push_back(model(word));
        exp_t_q.push_back(tid_next);
        if (model(word) !== word) n_clipped++;
        tid_next = ~tid_next;
        n_in++;
    end
    axis_rx_tvalid <= 1'b0;
    $fclose(fd);

    repeat (50) @(posedge clk);   // let the pipeline drain
    $display("Done: %0d in, %0d out, %0d samples clipped, %0d errors", n_in, n_out, n_clipped, errors);
    if (errors == 0 && n_in == n_out && n_clipped > 0) $display("RESULT: PASS");
    else                                               $display("RESULT: FAIL");
    $fclose(fo);
    $finish;
end

// ---------------- Monitor / checker ----------------
logic [31:0] e_d;
logic [2:0]  e_t;
always @(posedge clk) begin
    if (nreset && axis_tx_tvalid && axis_tx_tready) begin
        n_out++;
        $fdisplay(fo, "%0d", $signed(axis_tx_tdata[27:4]));
        if (exp_d_q.size() == 0) begin
            $error("Output with no expected sample");
            errors++;
        end else begin
            e_d = exp_d_q.pop_front();
            e_t = exp_t_q.pop_front();
            if (axis_tx_tdata !== e_d || axis_tx_tid !== e_t) begin
                $error("Mismatch #%0d: got %h tid=%0d, expected %h tid=%0d",
                       n_out, axis_tx_tdata, axis_tx_tid, e_d, e_t);
                errors++;
            end
        end
    end
end

// Protocol check: tdata/tid must be stable while tvalid && !tready
logic [31:0] hold_d; logic [2:0] hold_t; logic holding = 1'b0;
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
