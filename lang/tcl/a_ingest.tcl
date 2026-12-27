#!/usr/bin/env tclsh
# Speed Demon II practice — Track A (Ingest) in stock Tcl (core only, no packages).
#
#   tclsh lang/tcl/a_ingest.tcl <data_dir> <out_dir>
#
# Reads <data_dir>/requests.log and writes <out_dir>/summary.txt, byte-for-byte
# equivalent to the official naive reference (reference/a_ingest.py):
#   * hour bucket = fixed-width ISO-8601 prefix ts[0:13] . ":00:00Z"
#   * 5xx = three-digit status whose first byte is "5"
#   * nearest-rank percentiles: rank = (p*n + 99) / 100, 1-indexed
#   * order: hour asc, then endpoint as bytewise ASCII order
#   * composite key uses \x01 (below space, absent from ASCII endpoints) so a
#     plain `lsort -ascii` agrees with Python's (hour, endpoint) tuple order
#
# Toolchain note (2026-12-27): this is a practice-repo artefact only. The 2027
# race images (pinned, built from source) are published 2027-01-27; nothing here
# may be pushed to the 2027 car repository before the kickoff.

if {[llength $argv] != 2} {
    puts stderr "usage: a_ingest.tcl <data_dir> <out_dir>"
    exit 1
}
lassign $argv data_dir out_dir

set in [open [file join $data_dir "requests.log"] r]
fconfigure $in -translation lf -encoding utf-8

array set lat {}
array set err {}
array set hourCache {}

while {[gets $in line] >= 0} {
    set fields [lsearch -inline -all -not -exact [split $line " "] ""]
    if {[llength $fields] < 5} {
        continue ;# tolerate blank / malformed trailing lines the same way as the Perl port
    }
    lassign $fields ts method endpoint status latency_us
    set prefix [string range $ts 0 12]
    if {[info exists hourCache($prefix)]} {
        set hour $hourCache($prefix)
    } else {
        set hour "${prefix}:00:00Z"
        set hourCache($prefix) $hour
    }
    set key "${hour}\x01${endpoint}"
    if {![info exists lat($key)]} {
        set lat($key) {}
        set err($key) 0
    }
    lappend lat($key) [expr {$latency_us + 0}]
    if {[string length $status] == 3 && [string index $status 0] eq "5"} {
        incr err($key)
    }
}
close $in

file mkdir $out_dir
set out [open [file join $out_dir "summary.txt"] w]
fconfigure $out -translation lf -encoding utf-8

foreach key [lsort -ascii [array names lat]] {
    set pos [string first "\x01" $key]
    set hour [string range $key 0 [expr {$pos - 1}]]
    set endpoint [string range $key [expr {$pos + 1}] end]
    set values $lat($key)
    set n [llength $values]
    set sorted [lsort -integer $values]
    set p50 [lindex $sorted [expr {(50 * $n + 99) / 100 - 1}]]
    set p95 [lindex $sorted [expr {(95 * $n + 99) / 100 - 1}]]
    set p99 [lindex $sorted [expr {(99 * $n + 99) / 100 - 1}]]
    set errs $err($key)
    set ppm [expr {$errs * 1000000 / $n}]
    puts $out "$hour $endpoint $n $p50 $p95 $p99 $errs $ppm"
}
close $out
exit 0
