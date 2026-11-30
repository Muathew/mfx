// -----------------------------------------------------------------------------
// aud_mac : pipelined multiply-accumulate used by the FIR and IIR blocks
//
// One product per clock: present a / b with in_valid, mark the first and last term of a
// sum with in_first / in_last. Three register stages (operands, product, accumulator) map
// onto the A/B, M and P registers of a DSP48E2.
//
//   cycle    t        t+1         t+2               t+3
//            a,b in   operands    product           acc += product (acc = product if first)
//                                                    out_valid = 1 one cycle after the last term
//
// acc holds the finished sum while out_valid is high and until the next sum starts.
// -----------------------------------------------------------------------------
module aud_mac #(
    parameter int A_W   = 24,
    parameter int B_W   = 18,
    parameter int ACC_W = 48
)(
    input  logic                    clk,
    input  logic                    nreset,

    input  logic                    in_valid,
    input  logic                    in_first,
    input  logic                    in_last,
    input  logic signed [A_W-1:0]   a,
    input  logic signed [B_W-1:0]   b,

    output logic                    out_valid,
    output logic signed [ACC_W-1:0] acc
);

    logic                       v1, f1, l1, v2, f2, l2;
    logic signed [A_W-1:0]      a1;
    logic signed [B_W-1:0]      b1;
    logic signed [A_W+B_W-1:0]  p2;

    // control: reset
    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            {v1, f1, l1, v2, f2, l2} <= '0;
            out_valid                <= 1'b0;
        end else begin
            {v1, f1, l1} <= {in_valid, in_first, in_last};
            {v2, f2, l2} <= {v1, f1, l1};
            out_valid    <= v2 && l2;
        end
    end

    // datapath: no reset, so the registers can be absorbed into the DSP slice
    always_ff @(posedge clk) begin
        a1 <= a;
        b1 <= b;
        p2 <= a1 * b1;
        if (v2)
            acc <= (f2 ? ACC_W'(0) : acc) + ACC_W'(p2);
    end

endmodule
