# Batch run: log everything to the waveform database, run to $finish, quit.
# Open the result later with:  xsim --gui test_bitcrusher.wdb
log_wave -recursive *
run all
quit
