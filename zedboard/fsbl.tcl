if {$argc != 2} {error "Expected XSA and FSBL output directory"}
lassign $argv xsa out
hsi::open_hw_design [file normalize $xsa]
set cpus [hsi::get_cells -hier -filter {IP_NAME == ps7_cortexa9}]
if {[llength $cpus] == 0} {error "No Zynq Cortex-A9 in the XSA"}
set cpu [lindex [lsort $cpus] 0]
hsi::generate_app -hw [hsi::current_hw_design] -proc $cpu -os standalone \
    -app zynq_fsbl -dir [file normalize $out] -compile
hsi::close_hw_design [hsi::current_hw_design]
