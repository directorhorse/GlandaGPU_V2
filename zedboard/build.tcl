# vivado -mode batch -source zedboard/build.tcl -tclargs BOARD_REPO BUILD_DIR
if {$argc < 2 || $argc > 3} {error "Expected BOARD_REPO BUILD_DIR ?bd?"}
set root [file normalize [file join [file dirname [info script]] ..]]
set repo [file normalize [lindex $argv 0]]
set out [file normalize [lindex $argv 1]]
set bd_only [expr {$argc == 3 && [lindex $argv 2] eq "bd"}]
file mkdir $out

set_param board.repoPaths [list $repo]
set board [lindex [get_board_parts -quiet digilentinc.com:zedboard:part0:*] end]
if {$board eq ""} {error "Digilent ZedBoard board files not found in $repo"}
create_project glanda_zed [file join $out project] -part xc7z020clg484-1 -force
set_property board_part $board [current_project]
add_files [glob [file join $root rtl *.v]]
add_files -fileset constrs_1 [list [file join $root zedboard vga.xdc] [file join $root zedboard hdmi.xdc]]
update_compile_order -fileset sources_1

create_bd_design system
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 ps]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "1" Master "Disable" Slave "Disable"} $ps
set_property -dict [list CONFIG.PCW_USE_M_AXI_GP0 {1} CONFIG.PCW_USE_S_AXI_HP0 {1} \
    CONFIG.PCW_USE_S_AXI_HP1 {1} CONFIG.PCW_S_AXI_HP0_DATA_WIDTH {32} \
    CONFIG.PCW_S_AXI_HP1_DATA_WIDTH {32} CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
    CONFIG.PCW_USE_FABRIC_INTERRUPT {1} CONFIG.PCW_IRQ_F2P_INTR {1}] $ps
create_bd_cell -type module -reference glanda_v2 gpu

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 reset
# 100.8 MHz divided by four gives a 25.2 MHz pixel clock for both outputs.
create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 pixel_fabric
set_property -dict {CONFIG.PRIM_IN_FREQ 100.000 CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 100.800 CONFIG.RESET_TYPE ACTIVE_LOW} [get_bd_cells pixel_fabric]
connect_bd_net [get_bd_pins ps/FCLK_CLK0] [get_bd_pins pixel_fabric/clk_in1]
connect_bd_net [get_bd_pins ps/FCLK_RESET0_N] [get_bd_pins reset/ext_reset_in] [get_bd_pins pixel_fabric/resetn]
connect_bd_net [get_bd_pins pixel_fabric/locked] [get_bd_pins reset/dcm_locked]
connect_bd_net [get_bd_pins pixel_fabric/clk_out1] [get_bd_pins reset/slowest_sync_clk] \
    [get_bd_pins gpu/clk] [get_bd_pins ps/M_AXI_GP0_ACLK] \
    [get_bd_pins ps/S_AXI_HP0_ACLK] [get_bd_pins ps/S_AXI_HP1_ACLK]
connect_bd_net [get_bd_pins reset/peripheral_aresetn] [get_bd_pins gpu/resetn]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 irq_concat
set_property CONFIG.NUM_PORTS 16 [get_bd_cells irq_concat]
create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 zero
set_property CONFIG.CONST_VAL 0 [get_bd_cells zero]
connect_bd_net [get_bd_pins gpu/irq] [get_bd_pins irq_concat/In0]
for {set i 1} {$i < 16} {incr i} {
    connect_bd_net [get_bd_pins zero/dout] [get_bd_pins irq_concat/In$i]
}
connect_bd_net [get_bd_pins irq_concat/dout] [get_bd_pins ps/IRQ_F2P]

foreach {name src dst} {
    control ps/M_AXI_GP0 gpu/S_AXI
    render  gpu/M_RENDER ps/S_AXI_HP0
    scan    gpu/M_SCAN   ps/S_AXI_HP1
} {
    create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 $name
    set_property -dict {CONFIG.NUM_SI 1 CONFIG.NUM_MI 1} [get_bd_cells $name]
    connect_bd_intf_net [get_bd_intf_pins $src] [get_bd_intf_pins $name/S00_AXI]
    connect_bd_intf_net [get_bd_intf_pins $name/M00_AXI] [get_bd_intf_pins $dst]
    connect_bd_net [get_bd_pins pixel_fabric/clk_out1] [get_bd_pins $name/aclk]
    connect_bd_net [get_bd_pins reset/interconnect_aresetn] [get_bd_pins $name/aresetn]
}
foreach name {vga_hsync vga_vsync hdmi_clk hdmi_hsync hdmi_vsync hdmi_de} {
    connect_bd_net [create_bd_port -dir O $name] [get_bd_pins gpu/$name]
}
foreach name {vga_red vga_green vga_blue} {
    connect_bd_net [create_bd_port -dir O -from 3 -to 0 $name] [get_bd_pins gpu/$name]
}
connect_bd_net [create_bd_port -dir O -from 15 -to 0 hdmi_data] [get_bd_pins gpu/hdmi_data]
connect_bd_net [create_bd_port -dir I hdmi_int_n] [get_bd_pins gpu/hdmi_int_n]
foreach name {hdmi_sda hdmi_scl} {
    connect_bd_net [create_bd_port -dir IO $name] [get_bd_pins gpu/$name]
}

set control_segment [get_bd_addr_segs -of_objects [get_bd_intf_pins gpu/S_AXI]]
if {[llength $control_segment] != 1} {error "Expected one GPU MMIO address segment"}
assign_bd_address -target_address_space [get_bd_addr_spaces ps/Data] \
    -offset 0x43c00000 -range 4K $control_segment
assign_bd_address
validate_bd_design
save_bd_design
if {$bd_only} {exit}
set bd [get_files system.bd]
generate_target all $bd
add_files -norecurse [make_wrapper -files $bd -top]
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 6
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "Bitstream build failed: [get_property STATUS [get_runs impl_1]]"
}
open_run impl_1
report_timing_summary -file [file join $out timing.rpt]
report_utilization -file [file join $out utilization.rpt]
set paths [get_timing_paths -max_paths 1 -nworst 1 -delay_type max]
if {[llength $paths] == 0 || [get_property SLACK [lindex $paths 0]] < 0} {
    error "Implemented design did not meet setup timing"
}
set paths [get_timing_paths -max_paths 1 -nworst 1 -delay_type min]
if {[llength $paths] == 0 || [get_property SLACK [lindex $paths 0]] < 0} {
    error "Implemented design did not meet hold timing"
}
file copy -force [file join [get_property DIRECTORY [get_runs impl_1]] system_wrapper.bit] [file join $out glanda_zed.bit]
write_hw_platform -fixed -include_bit -force -file [file join $out glanda_zed.xsa]
