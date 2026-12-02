// -----------------------------------------------------------------------------
// aud_fifo_fwft : synchronous first-word-fall-through FIFO, block-RAM based
//
// dout/valid show the oldest entry; rd_en (only while valid) removes it. The storage read is
// registered (dout is the block RAM output register), so DEPTH can be large. A write while
// full is dropped and reported with full = 1. clear empties the FIFO in one clock.
// Capacity: DEPTH entries in the RAM + 1 on dout.
// level = entries held, including the one on dout.
// -----------------------------------------------------------------------------
module aud_fifo_fwft #(
    parameter int W     = 25,
    parameter int DEPTH = 4096                  // power of two
)(
    input  logic                     clk,
    input  logic                     nreset,
    input  logic                     clear,

    input  logic                     wr_en,
    input  logic [W-1:0]             din,
    output logic                     full,

    input  logic                     rd_en,
    output logic [W-1:0]             dout,
    output logic                     valid,

    output logic [$clog2(DEPTH)+1:0] level
);

    localparam int AW = $clog2(DEPTH);

    logic [W-1:0]  mem [DEPTH];
    logic [AW-1:0] wptr, rptr;
    logic [AW:0]   count;                       // entries in mem, not counting dout
    logic          wr, load;

    assign full  = (count == (AW+1)'(DEPTH));
    assign wr    = wr_en && !full;
    assign load  = (count != '0) && (!valid || rd_en);
    assign level = (AW+2)'(count) + (AW+2)'(valid);

    always_ff @(posedge clk) begin
        if (wr)   mem[wptr] <= din;
        if (load) dout      <= mem[rptr];
    end

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
            valid <= 1'b0;
        end else if (clear) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
            valid <= 1'b0;
        end else begin
            if (wr)   wptr <= wptr + 1'b1;
            if (load) rptr <= rptr + 1'b1;
            count <= count + (AW+1)'(wr) - (AW+1)'(load);
            if (load)       valid <= 1'b1;
            else if (rd_en) valid <= 1'b0;
        end
    end

endmodule
