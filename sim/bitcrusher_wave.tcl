# GUI run: add the interesting signals, then run to $finish.
# Tip: right-click in_l / out_l -> Waveform Style -> Analog to see the staircase.
log_wave -recursive *
add_wave_divider "controls"
add_wave /test_bitcrusher/enable
add_wave /test_bitcrusher/depth_sel -radix unsigned
add_wave /test_bitcrusher/rate_sel  -radix unsigned
add_wave_divider "audio L"
add_wave /test_bitcrusher/in_l  -radix signed
add_wave /test_bitcrusher/out_l -radix signed
add_wave_divider "audio R"
add_wave /test_bitcrusher/in_r  -radix signed
add_wave /test_bitcrusher/out_r -radix signed
add_wave_divider "AXIS"
add_wave /test_bitcrusher/axis_rx_tvalid
add_wave /test_bitcrusher/axis_rx_tready
add_wave /test_bitcrusher/axis_rx_tid
add_wave /test_bitcrusher/axis_tx_tvalid
add_wave /test_bitcrusher/axis_tx_tready
add_wave /test_bitcrusher/axis_tx_tid
add_wave_divider "DUT internals"
add_wave /test_bitcrusher/DUT0/en_q
add_wave /test_bitcrusher/DUT0/mask_q    -radix hex
add_wave /test_bitcrusher/DUT0/last_q    -radix unsigned
add_wave /test_bitcrusher/DUT0/restart
add_wave /test_bitcrusher/DUT0/hold_cnt  -radix unsigned
add_wave /test_bitcrusher/DUT0/hold_smp  -radix signed
run all
