#!/usr/bin/env perl
# Speed Demon II practice — Track A (Ingest) in stock Perl (no XS, no C modules).
#
#   perl lang/perl/a_ingest.pl <data_dir> <out_dir>
#
# Reads <data_dir>/requests.log and writes <out_dir>/summary.txt, byte-for-byte
# equivalent to the official naive reference (reference/a_ingest.py):
#   * hour bucket = fixed-width ISO-8601 prefix ts[0:13] . ":00:00Z"
#   * 5xx = three-digit status whose first byte is "5"
#   * nearest-rank percentiles: rank = (p*n + 99) div 100, 1-indexed
#   * order: hour asc, then endpoint as unsigned bytes (a "\0" separator makes
#     Perl's byte-wise string sort agree with Python tuple order, prefix first)
#
# Toolchain note (2026-12-27): this is a practice-repo artefact only. The 2027
# race images (pinned, built from source) are published 2027-01-27; nothing here
# may be pushed to the 2027 car repository before the kickoff.
use strict;
use warnings;

my ($data_dir, $out_dir) = @ARGV;
die "usage: a_ingest.pl <data_dir> <out_dir>\n" unless defined $out_dir;

open(my $in, '<', "$data_dir/requests.log") or die "open $data_dir/requests.log: $!\n";

my %lat;        # key => arrayref of integer latencies
my %err;        # key => 5xx count
my %hour_cache; # ts[0:13] => "....:00:00Z"

while (my $line = <$in>) {
    chomp $line;
    my ($ts, $method, $endpoint, $status, $latency) = split / /, $line;
    next unless defined $latency;          # tolerate a trailing blank line
    my $prefix = substr($ts, 0, 13);
    my $hour = $hour_cache{$prefix};
    $hour = $hour_cache{$prefix} = $prefix . ":00:00Z" unless defined $hour;
    my $key = $hour . "\0" . $endpoint;
    push @{ $lat{$key} }, $latency + 0;
    $err{$key}++ if length($status) == 3 && substr($status, 0, 1) eq '5';
}
close $in;

open(my $out, '>', "$out_dir/summary.txt") or die "open $out_dir/summary.txt: $!\n";
binmode($out);

for my $key (sort keys %lat) {
    my ($hour, $endpoint) = split /\0/, $key, 2;
    my $values = $lat{$key};
    my $n = scalar @$values;
    my @v = sort { $a <=> $b } @$values;
    my $p50 = $v[ int((50 * $n + 99) / 100) - 1 ];
    my $p95 = $v[ int((95 * $n + 99) / 100) - 1 ];
    my $p99 = $v[ int((99 * $n + 99) / 100) - 1 ];
    my $e = $err{$key} // 0;
    my $ppm = int($e * 1000000 / $n);
    print $out "$hour $endpoint $n $p50 $p95 $p99 $e $ppm\n";
}
close $out;
exit 0;
