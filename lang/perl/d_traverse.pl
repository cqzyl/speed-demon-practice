#!/usr/bin/env perl
# Track D (Traverse) in stock Perl: forward-star adjacency + per-query Dijkstra
# with a binary heap and generation-stamped distance array.
# Usage: perl lang/perl/d_traverse.pl <data_dir> <out_dir>
use strict;
use warnings;

my ($data_dir, $out_dir) = @ARGV;
die "usage: $0 <data_dir> <out_dir>\n" unless defined $out_dir;

open my $gf, '<', "$data_dir/graph.txt" or die "graph.txt: $!";
my $first = <$gf>;
defined $first or die "empty graph.txt";
my ($n, $m) = split ' ', $first;
my (@head, @to, @wt, @nxt);
@head = (-1) x $n;
my $e = 0;
while (my $line = <$gf>) {
    my ($u, $v, $w) = split ' ', $line;
    $to[$e]  = $v;
    $wt[$e]  = $w;
    $nxt[$e] = $head[$u];
    $head[$u] = $e;
    ++$e;
}
close $gf;

open my $qf, '<', "$data_dir/queries.txt" or die "queries.txt: $!";
my @queries;
while (my $line = <$qf>) {
    my ($s, $t) = split ' ', $line;
    push @queries, [$s, $t];
}
close $qf;

my (@dist, @seen, @hd, @hu);
my $gen = 0;
my @ans;

for my $q (@queries) {
    my ($s, $t) = @$q;
    ++$gen;
    @hd = (0);
    @hu = ();
    $seen[$s] = $gen;
    $dist[$s] = 0;
    my $hn = 1;
    # heap push (0, s)
    $hd[1] = 0;
    $hu[1] = $s;
    my $found = -1;

    while ($hn > 0) {
        my $d = $hd[1];
        my $u = $hu[1];
        $hd[1] = $hd[$hn];
        $hu[1] = $hu[$hn];
        pop @hd;
        pop @hu;
        --$hn;
        # sift down from root
        if ($hn > 0) {
            my $i = 1;
            while (1) {
                my $l = $i * 2;
                last if $l > $hn;
                my $r = $l + 1;
                my $c = ($r <= $hn && $hd[$r] < $hd[$l]) ? $r : $l;
                last if $hd[$c] >= $hd[$i];
                my $td = $hd[$i]; $hd[$i] = $hd[$c]; $hd[$c] = $td;
                my $tu = $hu[$i]; $hu[$i] = $hu[$c]; $hu[$c] = $tu;
                $i = $c;
            }
        }
        next if ($seen[$u] // 0) != $gen || $d > $dist[$u];
        if ($u == $t) {
            $found = $d;
            last;
        }
        for (my $ei = $head[$u]; $ei >= 0; $ei = $nxt[$ei]) {
            my $v = $to[$ei];
            my $nd = $d + $wt[$ei];
            next if ($seen[$v] // 0) == $gen && $nd >= $dist[$v];
            $seen[$v] = $gen;
            $dist[$v] = $nd;
            ++$hn;
            my $i = $hn;
            $hd[$i] = $nd;
            $hu[$i] = $v;
            while ($i > 1) {
                my $p = int($i / 2);
                last if $hd[$p] <= $hd[$i];
                my $td = $hd[$i]; $hd[$i] = $hd[$p]; $hd[$p] = $td;
                my $tu = $hu[$i]; $hu[$i] = $hu[$p]; $hu[$p] = $tu;
                $i = $p;
            }
        }
    }
    push @ans, $found;
}

open my $of, '>', "$out_dir/distances.txt" or die "distances.txt: $!";
print $of "$_\n" for @ans;
close $of;
