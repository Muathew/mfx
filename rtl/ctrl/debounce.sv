// -----------------------------------------------------------------------------
// aud_debounce : two-flop synchroniser + debouncer for W asynchronous, bouncing inputs
//
// A new input value is accepted only after all W bits have been stable for CYCLES clocks
// (default 10 ms at 100 MHz); all bits change together. Out of reset the output is 0.
// -----------------------------------------------------------------------------
module aud_debounce #(
    parameter int W      = 8,
    parameter int CYCLES = 1_000_000
)(
    input  logic         clk,
    input  logic         nreset,
    input  logic [W-1:0] din,               // raw pins
    output logic [W-1:0] dout               // debounced value
);

    localparam int CNT_W = (CYCLES > 1) ? $clog2(CYCLES) : 1;

    (* ASYNC_REG = "TRUE" *) logic [W-1:0] meta, sync;
    logic [W-1:0]     candidate;
    logic [CNT_W-1:0] stable_cnt;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            meta <= '0;
            sync <= '0;
        end else begin
            meta <= din;
            sync <= meta;
        end
    end

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            candidate  <= '0;
            dout       <= '0;
            stable_cnt <= '0;
        end else if (sync != candidate) begin
            candidate  <= sync;             // something moved: start timing again
            stable_cnt <= '0;
        end else if (stable_cnt == CNT_W'(CYCLES - 1)) begin
            dout       <= candidate;
        end else begin
            stable_cnt <= stable_cnt + 1'b1;
        end
    end

endmodule
