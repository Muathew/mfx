# RTL sources of the pedal chain in compile order (packages first), relative to the repo root.
# Read by scripts/add_pedal_chain.tcl, matlab/run_rtl_check.m and scripts/sim_system.tcl.
rtl/pkg/aud_pkg.sv
rtl/pkg/aud_coeffs_pkg.sv
rtl/dsp/mac.sv
rtl/dsp/fir_interp8.sv
rtl/dsp/fir_decim8.sv
rtl/dsp/clipper.sv
rtl/dsp/dc_blocker.sv
rtl/dsp/biquad.sv
rtl/dsp/noise_gate.sv
rtl/dsp/bitcrusher.sv
rtl/fx/fx_bypass.sv
rtl/fx/fx_noise_gate.sv
rtl/fx/fx_distortion.sv
rtl/fx/fx_bitcrusher.sv
rtl/ctrl/debounce.sv
rtl/ctrl/switch_ctrl.sv
rtl/ctrl/button_ctrl.sv
rtl/capture/fifo_fwft.sv
rtl/capture/capture.sv
rtl/top/pedal_chain.sv
rtl/top/pedal_chain_wrapper.v
