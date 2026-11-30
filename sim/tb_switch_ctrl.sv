// -----------------------------------------------------------------------------
// tb_switch_ctrl : self-checking unit test of aud_switch_ctrl (no audio, no MATLAB needed)
//
//  1. decode: every one of the 256 switch values gives the documented controls
//  2. debounce: bounces shorter than DEBOUNCE_CYCLES never change the setting, a stable change
//     is accepted after DEBOUNCE_CYCLES (and not before)
// Run: scripts/sim_switch_ctrl.bat
// -----------------------------------------------------------------------------
module tb_switch_ctrl;

timeunit 1ns;
timeprecision 1ps;

localparam int DEB = 16;

logic       clk = 1'b0, nreset = 1'b0;
logic [7:0] sw = '0;
logic       dist_enable, crush_enable;
logic [1:0] dist_drive;
logic [2:0] crush_depth_sel, crush_rate_sel;
logic [7:0] setting_o;

aud_switch_ctrl #(.DEBOUNCE_CYCLES(DEB)) dut (.*);

initial forever #5 clk = ~clk;

function automatic logic [2:0] code(input logic [1:0] f);
    case (f) 2'd0: return 3'd0; 2'd1: return 3'd2; 2'd2: return 3'd3; default: return 3'd4; endcase
endfunction

int errors = 0;

initial begin
    repeat (5) @(posedge clk);
    nreset <= 1'b1;

    // 1. decode
    for (int v = 0; v < 256; v++) begin
        sw <= 8'(v);
        repeat (DEB + 6) @(posedge clk);
        if (dist_enable !== sw[0] || crush_enable !== sw[1] || dist_drive !== sw[3:2] ||
            crush_depth_sel !== code(sw[5:4]) || crush_rate_sel !== code(sw[7:6])) begin
            $display("ERROR: decode of %08b", sw);
            errors++;
        end
    end

    // 2. debounce
    sw <= 8'h00;
    repeat (DEB + 6) @(posedge clk);
    for (int i = 0; i < 50; i++) begin
        sw <= i[0] ? 8'h00 : 8'hFF;
        repeat ($urandom_range(DEB - 4, 1)) begin
            @(posedge clk);
            if (dut.setting !== 8'h00) errors++;
        end
    end
    sw <= 8'h00;
    repeat (DEB + 6) @(posedge clk);
    if (dut.setting !== 8'h00) errors++;
    sw <= 8'h5B;
    repeat (DEB) begin
        @(posedge clk);
        if (dut.setting !== 8'h00) errors++;
    end
    repeat (8) @(posedge clk);
    if (dut.setting !== 8'h5B) errors++;

    $display("tb_switch_ctrl: %0d errors", errors);
    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL");
    $finish;
end

endmodule
