// -----------------------------------------------------------------------------
// aud_button_ctrl : the AUP-ZU3 push buttons (active high) as pedal controls
//
//   BTN0  noise gate on / off          (toggles on each press; on after reset)
//   BTN1  noise gate threshold         (steps 0 -> 1 -> 2 -> 3 -> 0; GATE_DEFAULT_SEL after reset)
//   BTN2, BTN3  not used
//
// Buttons are synchronised and debounced (aud_debounce); an action happens on the press edge.
// Thresholds per step: aud_coeffs_pkg::GATE_OPEN (generated from matlab/pedal_params.m).
// -----------------------------------------------------------------------------
module aud_button_ctrl #(
    parameter int DEBOUNCE_CYCLES = 1_000_000
)(
    input  logic       clk,
    input  logic       nreset,
    input  logic [3:0] btn,                 // raw pins

    output logic       gate_enable,
    output logic [1:0] gate_sel
);

    logic [3:0] btn_db, btn_prev, press;

    aud_debounce #(.W(4), .CYCLES(DEBOUNCE_CYCLES)) u_debounce (
        .clk    (clk),
        .nreset (nreset),
        .din    (btn),
        .dout   (btn_db)
    );

    assign press = btn_db & ~btn_prev;

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            btn_prev    <= '0;
            gate_enable <= 1'b1;
            gate_sel    <= 2'(aud_coeffs_pkg::GATE_DEFAULT_SEL);
        end else begin
            btn_prev <= btn_db;
            if (press[0]) gate_enable <= !gate_enable;
            if (press[1]) gate_sel    <= gate_sel + 1'b1;
        end
    end

endmodule
