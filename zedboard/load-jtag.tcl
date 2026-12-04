# Start from cold JTAG mode. Leaves core 0 stopped and selected.
proc glanda_load {hw} {
    set hw [file normalize $hw]
    set bit [file join $hw glanda_zed.bit]
    set init [file join $hw ps7_init.tcl]
    foreach path [list $bit $init] {
        if {![file isfile $path]} {error "Missing $path"}
    }

    connect -url tcp:127.0.0.1:3121
    targets -set -filter {name == "APU"}
    set mode [lindex [mrd -address-space AP0 -value 0xf800025c] 0]
    if {$mode & 0x1f} {error "Use JTAG boot mode before initializing the board"}
    rst -system
    after 1500
    targets -set -nocase -filter {name =~ "ARM Cortex-A9*#0"}
    if {[catch {stop} message] && $message ne "Already stopped"} {error $message}
    uplevel #0 [list source $init]
    ps7_init
    targets -set -nocase -filter {name == "xc7z020"}
    fpga -file $bit
    targets -set -nocase -filter {name =~ "ARM Cortex-A9*#0"}
    ps7_post_config
}
