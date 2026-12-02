################################################################
# Puts aud_pedal_chain_wrap between the I2S receiver and transmitter of the open project's
# block design and brings the 8 slide switches and 4 push buttons out as the top-level ports
# PL_USER_SW[7:0] / PL_USER_PB[3:0]
# (pins in constraints/zu3.xdc). Also:
#   * keeps the project's RTL sources equal to rtl/files.f (adds new files, removes files
#     from the repo's rtl/ folder that are no longer listed)
#   * sets C_32BIT_LR = 1 on both I2S IPs: 32-bit slots, so the driver's SCLK divider (2) gives
#     LRCLK = 3.072 MHz / 64 = 48 kHz, the rate the AIC3104 converts at. With 24-bit slots the
#     same divider gives 64 kHz on the wires while the codec runs at 48 kHz.
#
# Works on a plain loopback (RX -> TX) and on a design that has the older
# aud_distortion_wrap in the path. Safe to run again: it just refreshes the module reference.
#
# Usage, in the Vivado Tcl console with the project open:
#   source <repo>/scripts/add_pedal_chain.tcl
# then generate the bitstream as usual.
################################################################

set repo [file normalize [file join [file dirname [info script]] ..]]

# ---- sources ----
set want {}
set fh [open [file join $repo rtl files.f] r]
foreach line [split [read $fh] "\n"] {
    set line [string trim $line]
    if {$line eq "" || [string index $line 0] eq "#"} continue
    lappend want [file normalize [file join $repo $line]]
}
close $fh
set rtl_dir [file normalize [file join $repo rtl]]
foreach f [get_files -quiet -of_objects [get_filesets sources_1]] {
    set n [file normalize $f]
    if {[string first $rtl_dir $n] == 0 && [lsearch -exact $want $n] < 0} {
        puts "add_pedal_chain: removing $n (not in rtl/files.f)"
        remove_files -fileset sources_1 $f
    }
}
foreach f $want {
    if {[llength [get_files -quiet -of_objects [get_filesets sources_1] $f]] == 0} {
        add_files -norecurse -fileset sources_1 $f
    }
}
set xdc [file join $repo constraints zu3.xdc]
if {[llength [get_files -quiet -of_objects [get_filesets constrs_1] $xdc]] == 0} {
    add_files -norecurse -fileset constrs_1 $xdc
}
update_compile_order -fileset sources_1

# ---- block design ----
set bd_file [get_files -filter {FILE_TYPE == "Block Designs"}]
if {[llength $bd_file] != 1} { error "expected exactly one block design in the project" }
open_bd_design $bd_file

set rx [get_bd_cells -hierarchical -filter {VLNV =~ "xilinx.com:ip:i2s_receiver:*"}]
set tx [get_bd_cells -hierarchical -filter {VLNV =~ "xilinx.com:ip:i2s_transmitter:*"}]
if {[llength $rx] != 1 || [llength $tx] != 1} { error "I2S receiver/transmitter not found" }
set_property CONFIG.C_32BIT_LR 1 $rx
set_property CONFIG.C_32BIT_LR 1 $tx

if {[llength [get_bd_cells -quiet -hierarchical -filter {NAME == "pedal_chain_0"}]]} {
    update_compile_order -fileset sources_1
    set ref [get_property CONFIG.Component_Name \
        [get_bd_cells -hierarchical -filter {NAME == "pedal_chain_0"}]]
    update_module_reference $ref
} else {
    # remove the previous effect block and any direct RX -> TX connection
    set old [get_bd_cells -quiet -hierarchical -filter {NAME =~ "aud_distortion_wrap*"}]
    if {[llength $old]} { delete_bd_objs $old }
    set direct [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins $rx/m_axis_aud]]
    if {[llength $direct]} { delete_bd_objs $direct }

    # build the block next to the receiver, e.g. inside the /Audio hierarchy
    set parent [file dirname [string cat / [string trimleft $rx /]]]
    current_bd_instance $parent

    set chain [create_bd_cell -type module -reference aud_pedal_chain_wrap pedal_chain_0]
    connect_bd_intf_net [get_bd_intf_pins $rx/m_axis_aud]      [get_bd_intf_pins $chain/axis_rx]
    connect_bd_intf_net [get_bd_intf_pins $chain/axis_tx]      [get_bd_intf_pins $tx/s_axis_aud]
    # same clock and reset as the AXI4-Stream side of the receiver
    connect_bd_net [get_bd_pins $rx/m_axis_aud_aclk]    [get_bd_pins $chain/clk]
    connect_bd_net [get_bd_pins $rx/m_axis_aud_aresetn] [get_bd_pins $chain/nreset]

    current_bd_instance /
    set sw_port [create_bd_port -dir I -from 7 -to 0 PL_USER_SW]
    if {$parent ne "/"} {
        # route through the hierarchy that holds the audio blocks
        set hier_pin [create_bd_pin -dir I -from 7 -to 0 $parent/PL_USER_SW]
        connect_bd_net $sw_port $hier_pin
        connect_bd_net $hier_pin [get_bd_pins $chain/PL_USER_SW]
    } else {
        connect_bd_net $sw_port [get_bd_pins $chain/PL_USER_SW]
    }
}

# ---- status read-back for the PS: 16-bit input AXI GPIO 'axi_gpio_sw' <- pedal_setting ----
# The app polls it and prints the pedal settings on the UART when they change.
if {[llength [get_bd_cells -quiet /axi_gpio_sw]] == 0} {
    set chain [get_bd_cells -hierarchical -filter {NAME == "pedal_chain_0"}]
    set parent [file dirname [string cat / [string trimleft $chain /]]]
    current_bd_instance /
    set gpio [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:2.0 axi_gpio_sw]
    set_property -dict [list CONFIG.C_GPIO_WIDTH 16 CONFIG.C_ALL_INPUTS 1] $gpio

    # one more master port on the interconnect that already serves the other peripherals
    set ref_gpio [get_bd_cells /axi_gpio_led]
    set ic [get_bd_cells -of_objects [get_bd_intf_pins -of_objects \
        [get_bd_intf_nets -of_objects [get_bd_intf_pins $ref_gpio/S_AXI]] -filter {MODE == Master}]]
    set n [get_property CONFIG.NUM_MI $ic]
    set_property CONFIG.NUM_MI [expr {$n + 1}] $ic
    set mi [format M%02d $n]
    connect_bd_intf_net [get_bd_intf_pins $ic/${mi}_AXI] [get_bd_intf_pins $gpio/S_AXI]
    # same clock and reset nets as axi_gpio_led
    set clk_net [get_bd_nets -of_objects [get_bd_pins $ref_gpio/s_axi_aclk]]
    set rst_net [get_bd_nets -of_objects [get_bd_pins $ref_gpio/s_axi_aresetn]]
    connect_bd_net -net $clk_net [get_bd_pins $gpio/s_axi_aclk] [get_bd_pins $ic/${mi}_ACLK]
    connect_bd_net -net $rst_net [get_bd_pins $gpio/s_axi_aresetn] [get_bd_pins $ic/${mi}_ARESETN]

    if {$parent ne "/"} {
        set hier_pin [create_bd_pin -dir O -from 15 -to 0 $parent/pedal_setting]
        connect_bd_net [get_bd_pins $chain/pedal_setting] $hier_pin
        connect_bd_net $hier_pin [get_bd_pins $gpio/gpio_io_i]
    } else {
        connect_bd_net [get_bd_pins $chain/pedal_setting] [get_bd_pins $gpio/gpio_io_i]
    }
    assign_bd_address [get_bd_addr_segs $gpio/S_AXI/Reg]
}

# ---- designs from before the noise gate: 8-bit status, no push buttons ----
set chain  [get_bd_cells -hierarchical -filter {NAME == "pedal_chain_0"}]
set parent [file dirname [string cat / [string trimleft $chain /]]]
current_bd_instance /
set gpio [get_bd_cells /axi_gpio_sw]
set_property CONFIG.C_GPIO_WIDTH 16 $gpio
if {$parent ne "/" && [get_property LEFT [get_bd_pins $parent/pedal_setting]] != 15} {
    # a hierarchy pin's width is read-only: replace the 8-bit pin and its nets
    delete_bd_objs [get_bd_nets -of_objects [get_bd_pins $chain/pedal_setting]]                    [get_bd_nets -of_objects [get_bd_pins $gpio/gpio_io_i]]
    delete_bd_objs [get_bd_pins $parent/pedal_setting]
    set hier_pin [create_bd_pin -dir O -from 15 -to 0 $parent/pedal_setting]
    connect_bd_net [get_bd_pins $chain/pedal_setting] $hier_pin
    connect_bd_net $hier_pin [get_bd_pins $gpio/gpio_io_i]
}
if {[llength [get_bd_ports -quiet PL_USER_PB]] == 0} {
    set pb_port [create_bd_port -dir I -from 3 -to 0 PL_USER_PB]
    if {$parent ne "/"} {
        set hier_pin [create_bd_pin -dir I -from 3 -to 0 $parent/PL_USER_PB]
        connect_bd_net $pb_port $hier_pin
        connect_bd_net $hier_pin [get_bd_pins $chain/PL_USER_PB]
    } else {
        connect_bd_net $pb_port [get_bd_pins $chain/PL_USER_PB]
    }
}

# ---- capture registers (aud_capture in the wrapper): s_axi on a new interconnect master port ----
if {[llength [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins $chain/s_axi]]] == 0} {
    current_bd_instance /
    set ref_gpio [get_bd_cells /axi_gpio_led]
    set ic [get_bd_cells -of_objects [get_bd_intf_pins -of_objects         [get_bd_intf_nets -of_objects [get_bd_intf_pins $ref_gpio/S_AXI]] -filter {MODE == Master}]]
    set n [get_property CONFIG.NUM_MI $ic]
    set_property CONFIG.NUM_MI [expr {$n + 1}] $ic
    set mi [format M%02d $n]
    if {$parent ne "/"} {
        set hp [create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:aximm_rtl:1.0 $parent/s_axi_capture]
        connect_bd_intf_net [get_bd_intf_pins $ic/${mi}_AXI] $hp
        connect_bd_intf_net $hp [get_bd_intf_pins $chain/s_axi]
    } else {
        connect_bd_intf_net [get_bd_intf_pins $ic/${mi}_AXI] [get_bd_intf_pins $chain/s_axi]
    }
    connect_bd_net -net [get_bd_nets -of_objects [get_bd_pins $ref_gpio/s_axi_aclk]] [get_bd_pins $ic/${mi}_ACLK]
    connect_bd_net -net [get_bd_nets -of_objects [get_bd_pins $ref_gpio/s_axi_aresetn]] [get_bd_pins $ic/${mi}_ARESETN]
    # fixed address, used by sw/app/capture.c
    assign_bd_address -offset 0x80060000 -range 64K [get_bd_addr_segs -of_objects [get_bd_intf_pins $chain/s_axi]]
}

validate_bd_design
save_bd_design
make_wrapper -files $bd_file -top -force
update_compile_order -fileset sources_1
puts "add_pedal_chain: done"
