#!/usr/bin/env perl
# Track D (Traverse) in stock Perl: two-pass CSR build + bidirectional Dijkstra.
# Pass 1 counts out/in degrees; pass 2 fills forward/reverse CSR directly, so
# the three edge-tuple arrays are never materialised (saves ~3*m scalars).
# Usage: perl lang/perl/d_traverse.pl <data_dir> <out_dir>
use strict;
use warnings;

my ($data_dir, $out_dir) = @ARGV;
die "usage: $0 <data_dir> <out_dir>\n" unless defined $out_dir;

my $graph_path = "$data_dir/graph.txt";
open my $gf, '<', $graph_path or die "graph.txt: $!";
my $first = <$gf>;
defined $first or die "empty graph.txt";
my ($n, $m) = split ' ', $first;
my @od = (0) x $n;
my @id = (0) x $n;
while (my $line = <$gf>) {
    my ($u, $v) = split ' ', $line;
    ++$od[$u];
    ++$id[$v];
}
close $gf;

my (@off, @roff, @cur, @rcur);
$off[0] = 0;
$roff[0] = 0;
$cur[0] = 0;
$rcur[0] = 0;
for my $i (0 .. $n - 1) {
    $off[$i + 1] = $off[$i] + $od[$i];
    $roff[$i + 1] = $roff[$i] + $id[$i];
    $cur[$i + 1] = $off[$i + 1];
    $rcur[$i + 1] = $roff[$i + 1];
}
my (@to, @wt, @rto, @rwt);
$#to = $m - 1;
$#wt = $m - 1;
$#rto = $m - 1;
$#rwt = $m - 1;

open $gf, '<', $graph_path or die "graph.txt: $!";
<$gf>;    # skip header
while (my $line = <$gf>) {
    my ($u, $v, $w) = split ' ', $line;
    my $p = $cur[$u]++;
    $to[$p] = $v;
    $wt[$p] = $w;
    my $q = $rcur[$v]++;
    $rto[$q] = $u;
    $rwt[$q] = $w;
}
close $gf;
undef @od; undef @id; undef @cur; undef @rcur;

open my $qf, '<', "$data_dir/queries.txt" or die "queries.txt: $!";
my @queries;
while (my $line = <$qf>) {
    my ($s, $t) = split ' ', $line;
    push @queries, [$s, $t];
}
close $qf;

my @sf = (0) x $n;
my @sb = (0) x $n;
my (@df, @db);
my @fd; my @fu;
my @bd; my @bu;
my $gen = 0;
my @ans;
my $INF = 9_000_000_000_000_000_000;

for my $q (@queries) {
    my ($s, $t) = @$q;
    if ($s == $t) {
        push @ans, 0;
        next;
    }
    ++$gen;
    @fd = (0); @fu = ();
    @bd = (0); @bu = ();
    $sf[$s] = $gen; $df[$s] = 0;
    $sb[$t] = $gen; $db[$t] = 0;
    $fd[1] = 0; $fu[1] = $s;
    $bd[1] = 0; $bu[1] = $t;
    my ($fn, $bn) = (1, 1);
    my $best = $INF;

    while ($fn > 0 && $bn > 0) {
        my $fmin = $fd[1];
        my $bmin = $bd[1];
        last if $fmin + $bmin >= $best;

        # Always expand the heap with the smaller minimum; ties go forward.
        my $forward = ($fmin <= $bmin);
        my $d = $forward ? $fmin : $bmin;
        my $u;
        my $hs = $forward ? \@fd : \@bd;
        my $us = $forward ? \@fu : \@bu;
        my $seen = $forward ? \@sf : \@sb;
        my $dist = $forward ? \@df : \@db;
        my $other_seen = $forward ? \@sb : \@sf;
        my $other_dist = $forward ? \@db : \@df;
        my $starts = $forward ? \@off : \@roff;
        my $targets = $forward ? \@to : \@rto;
        my $weights = $forward ? \@wt : \@rwt;
        my $hn = $forward ? \$fn : \$bn;

        # Pop heap root and sift down.
        my $hd = $hs;
        my $hu = $us;
        $u = $hu->[1];
        $hd->[1] = $hd->[$$hn];
        $hu->[1] = $hu->[$$hn];
        pop @$hd;
        pop @$hu;
        --$$hn;
        if ($$hn > 0) {
            my $i = 1;
            while (1) {
                my $l = $i * 2;
                last if $l > $$hn;
                my $r = $l + 1;
                my $c = ($r <= $$hn && $hd->[$r] < $hd->[$l]) ? $r : $l;
                last if $hd->[$c] >= $hd->[$i];
                my $td = $hd->[$i]; $hd->[$i] = $hd->[$c]; $hd->[$c] = $td;
                my $tu = $hu->[$i]; $hu->[$i] = $hu->[$c]; $hu->[$c] = $tu;
                $i = $c;
            }
        }
        next if $seen->[$u] == $gen && $d > $dist->[$u];
        if ($other_seen->[$u] == $gen) {
            my $cand = $d + $other_dist->[$u];
            $best = $cand if $cand < $best;
        }
        my $hi = $starts->[$u + 1];
        for (my $ei = $starts->[$u]; $ei < $hi; ++$ei) {
            my $v = $targets->[$ei];
            my $nd = $d + $weights->[$ei];
            next if $seen->[$v] == $gen && $nd >= $dist->[$v];
            $seen->[$v] = $gen;
            $dist->[$v] = $nd;
            if ($other_seen->[$v] == $gen) {
                my $cand = $nd + $other_dist->[$v];
                $best = $cand if $cand < $best;
            }
            my $cnt = ++$$hn;
            my $i = $cnt;
            while ($i > 1) {
                my $p = $i >> 1;
                last if $hd->[$p] <= $nd;
                $hd->[$i] = $hd->[$p];
                $hu->[$i] = $hu->[$p];
                $i = $p;
            }
            $hd->[$i] = $nd;
            $hu->[$i] = $v;
        }
    }
    push @ans, ($best < $INF ? $best : -1);
}

open my $of, '>', "$out_dir/distances.txt" or die "distances.txt: $!";
print $of "$_\n" for @ans;
close $of;
