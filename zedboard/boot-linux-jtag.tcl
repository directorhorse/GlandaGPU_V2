# XSCT hardware-dir existing-Buildroot-images-dir linux-artifacts-dir
if {$argc != 3} {error "Expected hardware directory, Buildroot images directory, and Linux artifacts directory"}
lassign $argv hw images linux
set paths [list [file join $images u-boot.elf] [file join $images uImage] \
    [file join $images uInitrd] [file join $linux system-glanda.dtb] [file join $linux boot-glanda.scr]]
foreach path $paths {
    if {![file isfile $path]} {error "Missing $path"}
}
source [file join [file dirname [info script]] load-jtag.tcl]
glanda_load $hw
dow [lindex $paths 0]
dow -data [lindex $paths 1] 0x02000000
dow -data [lindex $paths 2] 0x08000000
dow -data [lindex $paths 3] 0x01f00000
dow -data [lindex $paths 4] 0x03000000
con
disconnect
