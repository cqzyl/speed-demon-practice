#!/usr/bin/env tclsh
# Track C (Join) in stock Tcl 8.6: byte-level CSV parser + hash join + aggregates.
# Usage: tclsh lang/tcl/c_join.tcl <data_dir> <out_dir>
# Files are read in binary mode, so string length == UTF-8 byte length.
if {$argc < 2} {
    error "usage: tclsh $argv0 <data_dir> <out_dir>"
}
set data_dir [lindex $argv 0]
set out_dir  [lindex $argv 1]

proc read_binary {path} {
    set f [open $path rb]
    fconfigure $f -translation binary -encoding binary
    set data [read $f]
    close $f
    return $data
}

# Match pattern at exactly $pos; return {start end} indices or raise.
proc match_at {buf pos pattern} {
    if {[regexp -start $pos -indices -- $pattern $buf m] && [lindex $m 0] == $pos} {
        return $m
    }
    error "parse failed at $pos near [string range $buf $pos [expr {$pos + 24}]]"
}

# Regions lookup table.
array set regions {}
set rbuf [read_binary [file join $data_dir regions.csv]]
set rbuf [string range $rbuf [expr {[string first "\n" $rbuf] + 1}] end]
foreach line [split $rbuf "\n"] {
    if {$line eq ""} { continue }
    set comma [string first "," $line]
    set rid [string range $line 0 [expr {$comma - 1}]]
    set country [string range $line [expr {$comma + 1}] end]
    set country [string trimright $country "\r"]
    set regions($rid) $country
}

# Records stream.
set buf [read_binary [file join $data_dir records.csv]]
set total [string length $buf]
set bom "\xEF\xBB\xBF"
set start 0
if {[string range $buf 0 2] eq $bom} { set start 3 }
set eol [string first "\n" $buf $start]
if {$eol < 0} { error "missing records header" }
set header [string trimright [string range $buf $start [expr {$eol - 1}]] "\r"]
if {$header ne "id,name,note,region_id,amount"} { error "bad records header: $header" }
set pos [expr {$eol + 1}]

array set cnt {}
array set idsum {}
array set amtsum {}
array set amin {}
array set amax {}
array set nb {}
array set nn {}
array set ndistinct {}
array set names {}

while {$pos < $total} {
    # Optional BOM at the start of a record.
    if {[string range $buf $pos [expr {$pos + 2}]] eq $bom} {
        incr pos 3
    }
    # id
    set m [match_at $buf $pos {[0-9]+,}]
    set comma [lindex $m 1]
    set id [string range $buf $pos [expr {$comma - 1}]]
    set pos [expr {$comma + 1}]

    # name field (quoted or unquoted), then comma
    if {[string index $buf $pos] eq "\""} {
        set m [match_at $buf $pos {"(?:[^"]|"")*"}]
        set qend [lindex $m 1]
        set name [string range $buf [expr {$pos + 1}] [expr {$qend - 1}]]
        set name [string map [list "\"\"" "\""] $name]
        set pos [expr {$qend + 1}]
        if {[string index $buf $pos] ne ","} { error "comma after name at $pos" }
        incr pos
    } else {
        set m [match_at $buf $pos {[^,\r\n]*}]
        set e [lindex $m 1]
        set name [string range $buf $pos [expr {$e - 1}]]
        if {$e < $pos} { incr pos } else { set pos [expr {$e + 1}] }
    }

    # note field (quoted or unquoted), then comma
    if {[string index $buf $pos] eq "\""} {
        set m [match_at $buf $pos {"(?:[^"]|"")*"}]
        set qend [lindex $m 1]
        set note [string range $buf [expr {$pos + 1}] [expr {$qend - 1}]]
        set note [string map [list "\"\"" "\""] $note]
        set pos [expr {$qend + 1}]
        if {[string index $buf $pos] ne ","} { error "comma after note at $pos" }
        incr pos
    } else {
        set m [match_at $buf $pos {[^,\r\n]*}]
        set e [lindex $m 1]
        set note [string range $buf $pos [expr {$e - 1}]]
        if {$e < $pos} { incr pos } else { set pos [expr {$e + 1}] }
    }

    # region_id
    set m [match_at $buf $pos {[0-9]+,}]
    set comma [lindex $m 1]
    set rid [string range $buf $pos [expr {$comma - 1}]]
    set pos [expr {$comma + 1}]

    # amount in exact cents
    set neg [expr {[string index $buf $pos] eq "-"}]
    if {$neg} { incr pos }
    if {[regexp -start $pos -indices -- {([0-9]+)\.([0-9]{2})} $buf m gwhole gfrac]
        && [lindex $m 0] == $pos} {
        scan [string range $buf [lindex $gwhole 0] [lindex $gwhole 1]] %d whole_n
        scan [string range $buf [lindex $gfrac 0] [lindex $gfrac 1]] %d frac_n
        set cents [expr {$whole_n * 100 + $frac_n}]
        if {$neg} { set cents [expr {-$cents}] }
        set pos [expr {[lindex $m 1] + 1}]
    } else {
        error "bad amount at $pos"
    }

    # record terminator: CRLF, LF or CR
    set ch [string index $buf $pos]
    if {$ch eq "\r"} {
        incr pos
        if {[string index $buf $pos] eq "\n"} { incr pos }
    } elseif {$ch eq "\n"} {
        incr pos
    } elseif {$pos != $total} {
        error "bad record terminator at $pos"
    }

    if {[info exists regions($rid)]} {
        set key $regions($rid)
    } else {
        set key _UNMATCHED
    }
    if {![info exists cnt($key)]} {
        set cnt($key) 0
        set idsum($key) 0
        set amtsum($key) 0
        set amin($key) $cents
        set amax($key) $cents
        set nb($key) 0
        set nn($key) 0
        set ndistinct($key) 0
    }
    incr cnt($key)
    set idsum($key) [expr {$idsum($key) + $id}]
    set amtsum($key) [expr {$amtsum($key) + $cents}]
    if {$cents < $amin($key)} { set amin($key) $cents }
    if {$cents > $amax($key)} { set amax($key) $cents }
    if {![info exists names($key,$name)]} {
        set names($key,$name) 1
        incr ndistinct($key)
    }
    incr nb($key) [string length $name]
    incr nn($key) [string length $note]
}

proc fmt_cents {c} {
    set s [expr {$c < 0 ? "-" : ""}]
    set a [expr {$c < 0 ? -$c : $c}]
    return [format "%s%d.%02d" $s [expr {$a / 100}] [expr {$a % 100}]]
}

set of [open [file join $out_dir aggregates.txt] wb]
fconfigure $of -translation binary -encoding binary
foreach key [lsort [array names cnt]] {
    puts $of [format "%s %d %d %s %s %s %d %d %d" \
        $key $cnt($key) $idsum($key) \
        [fmt_cents $amtsum($key)] [fmt_cents $amin($key)] [fmt_cents $amax($key)] \
        $ndistinct($key) $nb($key) $nn($key)]
}
close $of
