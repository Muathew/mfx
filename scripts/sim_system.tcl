################################################################
# System simulation with the real Xilinx I2S IPs (sim/i2s_sys_tb.sv).
#
#   vivado -mode batch -source scripts/sim_system.tcl
#
# Creates (once) a scratch project in build/sim_system with i2s_rx_ip / i2s_tx_ip configured like
# the block design (C_DWIDTH = 24, C_32BIT_LR = 1, TX slave), syncs the simulation sources with
# rtl/files.f and writes the xsim scripts (compile.bat / elaborate.bat). matlab/run_system_check.m
# calls this script, runs the simulations and checks the results.
################################################################

set repo [file normalize [file join [file dirname [info script]] ..]]
set proj_dir [file join $repo build sim_system]

if {[file exists [file join $proj_dir syssim.xpr]]} {
    open_project [file join $proj_dir syssim.xpr]
} else {
    create_project syssim $proj_dir -part xczu3eg-sfvc784-2-e
    create_ip -name i2s_receiver -vendor xilinx.com -library ip -module_name i2s_rx_ip
    set_property -dict [list CONFIG.C_DWIDTH 24 CONFIG.C_32BIT_LR 1] [get_ips i2s_rx_ip]
    create_ip -name i2s_transmitter -vendor xilinx.com -library ip -module_name i2s_tx_ip
    set_property -dict [list CONFIG.C_DWIDTH 24 CONFIG.C_32BIT_LR 1 CONFIG.C_IS_MASTER 0] [get_ips i2s_tx_ip]
    generate_target all [get_ips]
    set_property top i2s_sys_tb [get_filesets sim_1]
    set_property xsim.simulate.runtime all [get_filesets sim_1]
}

# keep the simulation sources in sync with rtl/files.f
set want {}
set fh [open [file join $repo rtl files.f] r]
foreach line [split [read $fh] "\n"] {
    set line [string trim $line]
    if {$line eq "" || [string index $line 0] eq "#"} continue
    lappend want [file normalize [file join $repo $line]]
}
close $fh
lappend want [file normalize [file join $repo sim i2s_sys_tb.sv]]
foreach f [get_files -quiet -of_objects [get_filesets sim_1] -filter {FILE_TYPE != "IP"}] {
    if {[string match "*.xci" $f]} continue
    if {[lsearch -exact $want [file normalize $f]] < 0} { remove_files -fileset sim_1 $f }
}
foreach f $want {
    if {[llength [get_files -quiet -of_objects [get_filesets sim_1] $f]] == 0} {
        add_files -fileset sim_1 -norecurse $f
    }
}
set_property top i2s_sys_tb [get_filesets sim_1]
update_compile_order -fileset sim_1

# Only generate the xsim scripts: when Vivado runs in batch mode under another program, its own
# launch of compile.bat fails ("Spawn failed: Broken pipe"). The caller (run_system_check.m)
# runs compile.bat, then xelab/xsim once per <mode>:<switches> with -generic_top.
launch_simulation -simset sim_1 -mode behavioral -scripts_only
set sim_dir [file join [get_property DIRECTORY [current_project]] syssim.sim sim_1 behav xsim]
puts "=== sim_system: SIM_DIR $sim_dir"
close_project
