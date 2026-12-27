#!/usr/bin/env tclsh
# Speed Demon II practice — Tcl toolchain smoke (tclsh bytecode VM, no critcl).
if {[llength $argv] < 1} {
    puts stderr "usage: smoke.tcl <line-file>"
    exit 2
}
set fh [open [lindex $argv 0] r]
set line [gets $fh]
close $fh
set fields [split $line " "]
puts "tcl=[info patchlevel] fields=[llength $fields] endpoint=[lindex $fields 2]"
