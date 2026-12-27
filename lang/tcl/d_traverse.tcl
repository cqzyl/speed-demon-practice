#!/usr/bin/env tclsh
# Track D (Traverse) in stock Tcl 8.6: forward-star adjacency + per-query
# Dijkstra with a binary heap and generation-stamped distance array.
# Usage: tclsh lang/tcl/d_traverse.tcl <data_dir> <out_dir>
if {$argc < 2} {
    error "usage: tclsh $argv0 <data_dir> <out_dir>"
}
set data_dir [lindex $argv 0]
set out_dir  [lindex $argv 1]

set gf [open [file join $data_dir graph.txt] r]
lassign [gets $gf] n m
array set head {}
for {set u 0} {$u < $n} {incr u} {
    set head($u) -1
}
array set to {}
array set wt {}
array set nxt {}
set e 0
while {[gets $gf line] >= 0} {
    lassign $line u v w
    set to($e)  $v
    set wt($e)  $w
    set nxt($e) $head($u)
    set head($u) $e
    incr e
}
close $gf

set qf [open [file join $data_dir queries.txt] r]
set queries {}
while {[gets $qf line] >= 0} {
    lappend queries $line
}
close $qf

array set dist {}
array set gen {}
array set hd {}
array set hu {}
set g 0
set ans {}

foreach q $queries {
    lassign $q s t
    incr g
    set hn 1
    set hd(1) 0
    set hu(1) $s
    set dist($s) 0
    set gen($s) $g
    set found -1

    while {$hn > 0} {
        set d $hd(1)
        set u $hu(1)
        set hd(1) $hd($hn)
        set hu(1) $hu($hn)
        unset hd($hn)
        unset hu($hn)
        incr hn -1
        if {$hn > 0} {
            set i 1
            while {1} {
                set l [expr {$i * 2}]
                if {$l > $hn} { break }
                set r [expr {$l + 1}]
                set c $l
                if {$r <= $hn && $hd($r) < $hd($l)} { set c $r }
                if {$hd($c) >= $hd($i)} { break }
                set td $hd($i); set hd($i) $hd($c); set hd($c) $td
                set tu $hu($i); set hu($i) $hu($c); set hu($c) $tu
                set i $c
            }
        }
        if {![info exists gen($u)] || $gen($u) != $g || $d > $dist($u)} {
            continue
        }
        if {$u == $t} {
            set found $d
            break
        }
        set ei $head($u)
        while {$ei >= 0} {
            set v $to($ei)
            set nd [expr {$d + $wt($ei)}]
            if {![info exists gen($v)] || $gen($v) != $g || $nd < $dist($v)} {
                set gen($v) $g
                set dist($v) $nd
                incr hn
                set i $hn
                set hd($i) $nd
                set hu($i) $v
                while {$i > 1} {
                    set p [expr {$i / 2}]
                    if {$hd($p) <= $hd($i)} { break }
                    set td $hd($i); set hd($i) $hd($p); set hd($p) $td
                    set tu $hu($i); set hu($i) $hu($p); set hu($p) $tu
                    set i $p
                }
            }
            set ei $nxt($ei)
        }
    }
    lappend ans $found
}

set of [open [file join $out_dir distances.txt] w]
foreach a $ans {
    puts $of $a
}
close $of
