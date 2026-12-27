#!/usr/bin/env perl
# Track C (Join) in stock Perl: byte-level CSV parser + hash join + aggregates.
# Usage: perl lang/perl/c_join.pl <data_dir> <out_dir>
# Byte strings are used throughout, so length() is UTF-8 byte length.
use strict;
use warnings;

my ($data_dir, $out_dir) = @ARGV;
die "usage: $0 <data_dir> <out_dir>\n" unless defined $out_dir;

my %regions;
{
    open my $rf, '<:raw', "$data_dir/regions.csv" or die "regions.csv: $!";
    local $/;
    my $rbuf = <$rf>;
    close $rf;
    $rbuf =~ s/\Aregion_id,country\r?\n// or die "regions header";
    for my $line (split /\r?\n/, $rbuf) {
        next if $line eq '';
        my ($rid, $country) = split /,/, $line, 2;
        $regions{$rid} = $country;
    }
}

my %agg;
open my $cf, '<:raw', "$data_dir/records.csv" or die "records.csv: $!";
local $/;
my $buf = <$cf>;
close $cf;
my $len = length($buf);
pos($buf) = 0;

$buf =~ /\G(?:\xEF\xBB\xBF)?id,name,note,region_id,amount(?:\r\n|\n)/gc
    or die "records header";

while (pos($buf) < $len) {
    $buf =~ /\G(?:\xEF\xBB\xBF)?/gc;   # BOM at record boundary
    $buf =~ /\G([0-9]+),/gc or die "bad id at " . pos($buf);
    my $id = $1;

    # name field (quoted or unquoted)
    my $name;
    if ($buf =~ /\G"((?:[^"]|"")*)"/gc) {
        $name = $1;
        $name =~ s/""/"/g;
        $buf =~ /\G,/gc or die "comma after name";
    } elsif ($buf =~ /\G([^,\r\n]*),/gc) {
        $name = $1;
    } else {
        die "bad name at " . pos($buf);
    }

    # note field
    my $note;
    if ($buf =~ /\G"((?:[^"]|"")*)"/gc) {
        $note = $1;
        $note =~ s/""/"/g;
        $buf =~ /\G,/gc or die "comma after note";
    } elsif ($buf =~ /\G([^,\r\n]*),/gc) {
        $note = $1;
    } else {
        die "bad note at " . pos($buf);
    }

    $buf =~ /\G([0-9]+),/gc or die "bad region_id at " . pos($buf);
    my $rid = $1;
    $buf =~ /\G(-?)([0-9]+)\.([0-9]{2})/gc or die "bad amount at " . pos($buf);
    my $cents = int($2) * 100 + int($3);
    $cents = -$cents if $1 eq '-';
    $buf =~ /\G(?:\r\n|\n|\z)/gc or die "bad terminator at " . pos($buf);

    my $key = exists $regions{$rid} ? $regions{$rid} : '_UNMATCHED';
    my $a = $agg{$key};
    if (!defined $a) {
        $a = $agg{$key} = [0, 0, 0, $cents, $cents, {}, 0, 0];
    }
    $a->[0] += 1;
    $a->[1] += $id;
    $a->[2] += $cents;
    $a->[3] = $cents if $cents < $a->[3];
    $a->[4] = $cents if $cents > $a->[4];
    $a->[5]->{$name} = 1;
    $a->[6] += length($name);
    $a->[7] += length($note);
}

sub fmt_cents {
    my ($c) = @_;
    my $s = $c < 0 ? '-' : '';
    $c = -$c if $c < 0;
    return sprintf('%s%d.%02d', $s, int($c / 100), $c % 100);
}

open my $of, '>:raw', "$out_dir/aggregates.txt" or die "aggregates.txt: $!";
for my $key (sort keys %agg) {
    my $a = $agg{$key};
    print $of join(' ', $key, $a->[0], $a->[1],
                   fmt_cents($a->[2]), fmt_cents($a->[3]), fmt_cents($a->[4]),
                   scalar(keys %{$a->[5]}), $a->[6], $a->[7]), "\n";
}
close $of;
