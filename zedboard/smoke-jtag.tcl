# xsct smoke-jtag.tcl /directory/containing/glanda_zed.bit_and_ps7_init.tcl
if {$argc != 1} {error "Expected the hardware artifacts directory"}
source [file join [file dirname [info script]] load-jtag.tcl]
glanda_load [lindex $argv 0]

set mmio 0x43c00000
set frame0 0x1f000000
set frame1 0x1f100000
proc read32 {address} {return [lindex [mrd -force -value $address] 0]}
proc reg_read {offset} {
    global mmio
    return [read32 [expr {$mmio + $offset}]]
}
proc reg_write {offset value} {
    global mmio
    mwr -force [expr {$mmio + $offset}] $value
}
proc wait_mask {offset mask expected} {
    set end [expr {[clock milliseconds] + 5000}]
    while {([reg_read $offset] & $mask) != $expected} {
        if {[clock milliseconds] >= $end} {
            error [format "Timeout at register 0x%x (value 0x%08x)" $offset [reg_read $offset]]
        }
        after 10
    }
}
proc draw {command coord0 coord1 color} {
    reg_write 0x014 5
    reg_write 0x008 $coord0
    reg_write 0x00c $coord1
    reg_write 0x010 $color
    reg_write 0x004 [expr {0x10 | $command}]
    wait_mask 0x014 1 1
    if {[reg_read 0x014] & 4} {error "AXI render write error"}
}
proc check_word {address expected} {
    set value [read32 $address]
    if {$value != $expected} {
        error [format "DDR %08x expected %08x got %08x" $address $expected $value]
    }
}
if {[reg_read 0x020] != 0x474c0003} {error "GPU did not respond on PS AXI GP0"}
puts "GPU AXI4-Lite version register verified"
reg_write 0x014 0x1f
reg_write 0x01c $frame0
draw 1 0 0 0x1108
check_word $frame0 0x11081108
check_word [expr {$frame0+614396}] 0x11081108
draw 2 [expr {(60<<16)|80}] [expr {(100<<16)|160}] 0xf900
check_word [expr {$frame0+60*1280+80*2}] 0xf900f900
draw 3 [expr {(10<<16)|10}] [expr {(10<<16)|13}] 0xffff
check_word [expr {$frame0+10*1280+10*2}] 0xffffffff
puts "GPU AXI HP0 DDR clear, rectangle and line verified"

reg_write 0x104 $frame0
reg_write 0x100 1
wait_mask 0x108 0xffffffff $frame0
reg_write 0x01c $frame1
draw 1 0 0 0x118a
draw 2 [expr {(120<<16)|280}] [expr {(160<<16)|220}] 0x07f4
reg_write 0x104 $frame1
wait_mask 0x108 0xffffffff $frame1
set sequence [reg_read 0x110]
after 55
if {[reg_read 0x110] == $sequence || ([reg_read 0x014] & 0x18)} {
    error [format "Scanout failed: IRQ flags %08x" [reg_read 0x014]]
}
puts "Independent HP1 scanout, vblank and page flip verified"
disconnect
