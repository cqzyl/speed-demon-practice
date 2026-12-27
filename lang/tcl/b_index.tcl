#!/usr/bin/env tclsh
# Speed Demon II practice — Track B (Index) in stock Tcl (core only, no packages).
#
#   tclsh lang/tcl/b_index.tcl <data_dir> <out_dir>
#
# Reads <data_dir>/docs.txt and <data_dir>/queries.txt, writes
# <out_dir>/results.txt byte-for-byte equivalent to track-b/b_index.py:
#   * token = maximal run of ASCII [a-z0-9] after ASCII-lowercasing raw bytes
#   * BOOL: t1 OP t2 OP t3 ... applied left to right (AND / OR / NOT)
#   * PHRASE: docs with every term, then exact consecutive-token scan
#   * result line: count, sum of ids, then up to 10 smallest ids ascending
#
# Toolchain note (2026-12-27): practice-repo artefact only. The 2027 race images
# (pinned, built from source) are published 2027-01-27; nothing here may be
# pushed to the 2027 car repository before the kickoff.

if {[llength $argv] != 2} {
    puts stderr "usage: b_index.tcl <data_dir> <out_dir>"
    exit 1
}
lassign $argv data_dir out_dir

set lower_map {}
foreach {u l} {A a B b C c D d E e F f G g H h I i J j K k L l M m N n O o P p Q q R r S s T t U u V v W w X x Y y Z z} {
    lappend lower_map $u $l
}

array set texts {}
array set postings {}

set fin [open [file join $data_dir "docs.txt"] r]
fconfigure $fin -encoding binary -translation lf
set doc_id 0
while {[gets $fin line] >= 0} {
    set tab [string first "\t" $line]
    if {$tab < 0} { error "bad docs line $doc_id" }
    set id_field [string range $line 0 [expr {$tab - 1}]]
    if {$id_field != $doc_id} { error "doc id out of order at $doc_id" }
    set text [string map $lower_map [string range $line [expr {$tab + 1}] end]]
    set texts($doc_id) $text
    set seen [dict create]
    foreach tok [regexp -all -inline {[a-z0-9]+} $text] {
        dict set seen $tok 1
    }
    dict for {term _} $seen {
        if {![info exists postings($term)]} {
            set postings($term) [dict create]
        }
        dict set postings($term) $doc_id 1
    }
    incr doc_id
}
close $fin

proc dict_intersect {a b} {
    set next [dict create]
    if {[dict size $a] <= [dict size $b]} { set small $a; set large $b } else { set small $b; set large $a }
    dict for {d _} $small {
        if {[dict exists $large $d]} { dict set next $d 1 }
    }
    return $next
}

proc run_bool {words index_var} {
    upvar 1 $index_var postings
    set first [lindex $words 0]
    if {[info exists postings($first)]} { set result $postings($first) } else { set result [dict create] }
    set last [expr {[llength $words] - 1}]
    set i 1
    while {$i + 1 <= $last} {
        set op [lindex $words $i]
        set term [lindex $words [expr {$i + 1}]]
        if {[info exists postings($term)]} { set p $postings($term) } else { set p [dict create] }
        switch -- $op {
            AND { set result [dict_intersect $result $p] }
            OR  { set result [dict merge $result $p] }
            NOT {
                set next [dict create]
                dict for {d _} $result {
                    if {![dict exists $p $d]} { dict set next $d 1 }
                }
                set result $next
            }
            default { error "unknown operator $op" }
        }
        incr i 2
    }
    return $result
}

proc run_phrase {terms index_var texts_var} {
    upvar 1 $index_var postings $texts_var texts
    set k [llength $terms]
    set first [lindex $terms 0]
    if {[info exists postings($first)]} { set candidates $postings($first) } else { set candidates [dict create] }
    foreach term [lrange $terms 1 end] {
        if {[info exists postings($term)]} { set p $postings($term) } else { set p [dict create] }
        set candidates [dict_intersect $candidates $p]
    }
    set hits [dict create]
    dict for {d _} $candidates {
        set toks [regexp -all -inline {[a-z0-9]+} $texts($d)]
        set max_start [expr {[llength $toks] - $k}]
        for {set i 0} {$i <= $max_start} {incr i} {
            set ok 1
            for {set j 0} {$j < $k} {incr j} {
                if {[lindex $toks [expr {$i + $j}]] ne [lindex $terms $j]} {
                    set ok 0
                    break
                }
            }
            if {$ok} {
                dict set hits $d 1
                break
            }
        }
    }
    return $hits
}

proc format_result {set} {
    set ids [lsort -integer [dict keys $set]]
    set n [llength $ids]
    set sum 0
    foreach d $ids { incr sum $d }
    set top [expr {$n < 10 ? $n - 1 : 9}]
    return [concat [list $n $sum] [lrange $ids 0 $top]]
}

file mkdir $out_dir
set qfh [open [file join $data_dir "queries.txt"] r]
fconfigure $qfh -encoding binary -translation lf
set ofh [open [file join $out_dir "results.txt"] w]
fconfigure $ofh -encoding utf-8 -translation lf

while {[gets $qfh line] >= 0} {
    set sp [string first " " $line]
    if {$sp < 0} { error "bad query line" }
    set kind [string range $line 0 [expr {$sp - 1}]]
    set rest [string range $line [expr {$sp + 1}] end]
    if {$kind eq "BOOL"} {
        puts $ofh [format_result [run_bool [split $rest " "] postings]]
    } elseif {$kind eq "PHRASE"} {
        set inner [string range $rest 1 [expr {[string length $rest] - 2}]]
        puts $ofh [format_result [run_phrase [split $inner " "] postings texts]]
    } else {
        error "bad query kind $kind"
    }
}
close $qfh
close $ofh
exit 0
