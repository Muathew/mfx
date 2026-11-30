// -----------------------------------------------------------------------------
// aud_fx_bypass : true-bypass router around an effect's processing path
//
//            +--------------------------------------------+
//   s_axis --+--> fx_m_axis --> [ effect path ] --> fx_s_axis --+--> m_axis
//            +-------------------- bypass --------------------+
//
// active = 1 routes every beat through the effect, active = 0 passes it straight through
// (bit-exact, zero latency). 'active' follows 'enable' only at a safe moment:
//   * no beat is waiting at the input (so no TVALID is ever withdrawn), and
//   * no beat is inside the effect path (so beats can never overtake each other).
// While a change is pending the input is held (TREADY = 0) and the effect path drains.
//
// clear_fx = !active: the effect's state is held at zero while it is bypassed, so engaging a
// pedal always starts from silence (and the MATLAB model can start from zero state).
// -----------------------------------------------------------------------------
module aud_fx_bypass #(
    parameter int MAX_INFLIGHT = 15
)(
    input  logic        clk,
    input  logic        nreset,
    input  logic        enable,             // requested state, synchronous to clk
    output logic        active,             // current route
    output logic        clear_fx,

    // from the previous stage
    input  logic [31:0] s_axis_tdata,
    input  logic [2:0]  s_axis_tid,
    input  logic        s_axis_tvalid,
    output logic        s_axis_tready,

    // to the next stage
    output logic [31:0] m_axis_tdata,
    output logic [2:0]  m_axis_tid,
    output logic        m_axis_tvalid,
    input  logic        m_axis_tready,

    // into the effect path
    output logic [31:0] fx_m_axis_tdata,
    output logic [2:0]  fx_m_axis_tid,
    output logic        fx_m_axis_tvalid,
    input  logic        fx_m_axis_tready,

    // out of the effect path
    input  logic [31:0] fx_s_axis_tdata,
    input  logic [2:0]  fx_s_axis_tid,
    input  logic        fx_s_axis_tvalid,
    output logic        fx_s_axis_tready
);

    localparam int CNT_W = $clog2(MAX_INFLIGHT + 1);

    logic             hold;                 // input held while the route changes
    logic [CNT_W-1:0] inflight;
    logic             fx_in_hs, fx_out_hs;

    // ---------------- input side ----------------
    assign fx_m_axis_tdata  = s_axis_tdata;
    assign fx_m_axis_tid    = s_axis_tid;
    assign fx_m_axis_tvalid = s_axis_tvalid && !hold && active;
    assign s_axis_tready    = !hold && (active ? fx_m_axis_tready : m_axis_tready);

    // ---------------- output side ----------------
    assign m_axis_tdata     = active ? fx_s_axis_tdata  : s_axis_tdata;
    assign m_axis_tid       = active ? fx_s_axis_tid    : s_axis_tid;
    assign m_axis_tvalid    = active ? fx_s_axis_tvalid : (s_axis_tvalid && !hold);
    assign fx_s_axis_tready = active && m_axis_tready;

    assign fx_in_hs  = fx_m_axis_tvalid && fx_m_axis_tready;
    assign fx_out_hs = fx_s_axis_tvalid && fx_s_axis_tready;
    assign clear_fx  = !active;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            active   <= 1'b0;
            hold     <= 1'b0;
            inflight <= '0;
        end else begin
            inflight <= inflight + CNT_W'(fx_in_hs) - CNT_W'(fx_out_hs);

            if (!hold) begin
                // start a change only when no beat is waiting at the input, so holding the
                // input next cycle never withdraws a TVALID that was already shown
                if (enable != active && !(s_axis_tvalid && !s_axis_tready))
                    hold <= 1'b1;
            end else if (inflight == '0 && !fx_s_axis_tvalid) begin
                active <= enable;
                hold   <= 1'b0;
            end
        end
    end

endmodule
