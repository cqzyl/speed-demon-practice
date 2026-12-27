#!/usr/bin/env perl
# Speed Demon II practice — Track B (Index) in stock Perl (no XS, no C modules).
#
#   perl lang/perl/b_index.pl <data_dir> <out_dir>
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
use strict;
use warnings;

my ($data_dir, $out_dir) = @ARGV;
die "usage: b_index.pl <data_dir> <out_dir>\n" unless defined $out_dir;

my %index;   # term => { doc_id => 1 }
my @texts;   # doc_id => ASCII-lowercased raw text

open(my $docs, '<', "$data_dir/docs.txt") or die "open docs.txt: $!\n";
binmode($docs);
my $doc_id = 0;
while (my $line = <$docs>) {
    $line =~ s/\n\z//;
    my ($id_field, $text) = split /\t/, $line, 2;
    die "doc id out of order at $doc_id\n" unless defined $text && $id_field == $doc_id;
    $text =~ tr/A-Z/a-z/;
    $texts[$doc_id] = $text;
    my %seen;
    while ($text =~ /([a-z0-9]+)/g) {
        $seen{$1} = 1 unless exists $seen{$1};
    }
    for my $term (keys %seen) {
        $index{$term}{$doc_id} = 1;
    }
    $doc_id++;
}
close $docs;

sub format_result {
    my ($set) = @_;
    my @ids = sort { $a <=> $b } keys %$set;
    my $sum = 0;
    $sum += $_ for @ids;
    my $top = @ids < 10 ? $#ids : 9;
    return join(' ', scalar(@ids), $sum, @ids[0 .. $top]) . "\n";
}

sub run_bool {
    my ($words) = @_;
    my $result = $index{$words->[0]} || {};
    my $i = 1;
    while ($i + 1 <= $#$words) {
        my ($op, $term) = ($words->[$i], $words->[$i + 1]);
        my $postings = $index{$term} || {};
        my %next;
        if ($op eq 'AND') {
            for my $d (keys %$result) {
                $next{$d} = 1 if exists $postings->{$d};
            }
        } elsif ($op eq 'OR') {
            %next = (%$result, %$postings);
        } elsif ($op eq 'NOT') {
            for my $d (keys %$result) {
                $next{$d} = 1 unless exists $postings->{$d};
            }
        } else {
            die "unknown operator $op\n";
        }
        $result = \%next;
        $i += 2;
    }
    return $result;
}

sub run_phrase {
    my ($terms) = @_;
    my $k = scalar @$terms;
    my $candidates = $index{$terms->[0]} || {};
    for my $term (@$terms[1 .. $k - 1]) {
        my $postings = $index{$term} || {};
        my %next;
        for my $d (keys %$candidates) {
            $next{$d} = 1 if exists $postings->{$d};
        }
        $candidates = \%next;
    }
    my %hits;
    for my $d (keys %$candidates) {
        my @tokens = ($texts[$d] =~ /([a-z0-9]+)/g);
        for my $i (0 .. $#tokens - $k + 1) {
            my $ok = 1;
            for my $j (0 .. $k - 1) {
                if ($tokens[$i + $j] ne $terms->[$j]) {
                    $ok = 0;
                    last;
                }
            }
            if ($ok) {
                $hits{$d} = 1;
                last;
            }
        }
    }
    return \%hits;
}

open(my $queries, '<', "$data_dir/queries.txt") or die "open queries.txt: $!\n";
binmode($queries);
open(my $out, '>', "$out_dir/results.txt") or die "open results.txt: $!\n";
binmode($out);

while (my $line = <$queries>) {
    $line =~ s/\n\z//;
    my ($kind, $rest) = split / /, $line, 2;
    if ($kind eq 'BOOL') {
        print $out format_result(run_bool([split / /, $rest]));
    } elsif ($kind eq 'PHRASE') {
        die "bad phrase query\n" unless defined $rest && $rest =~ /\A"(.*)"\z/;
        print $out format_result(run_phrase([split / /, $1]));
    } else {
        die "bad query\n";
    }
}
close $queries;
close $out;
exit 0;
