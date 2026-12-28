#!/usr/bin/env perl
# Speed Demon II practice — Track B (Index) in stock Perl (no XS, no C modules).
# Fast variant: packed postings -> bitset index + C-level string bitwise boolean
# algebra + lookup-table result accounting.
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

my %post;        # term => arrayref of ascending doc ids while df <= $BIG_DF
my %bits;        # term => bit vector string, auto-extended by vec
my %last_seen;   # term => last doc_id that contributed a posting
my @texts;       # doc_id => ASCII-lowercased raw text

my $BIG_DF = 64;
open(my $docs, '<', "$data_dir/docs.txt") or die "open docs.txt: $!\n";
binmode($docs);
my $doc_id = 0;
while (my $line = <$docs>) {
    $line =~ s/\n\z//;
    my ($id_field, $text) = split /\t/, $line, 2;
    die "doc id out of order at $doc_id\n" unless defined $text && $id_field == $doc_id;
    $text =~ tr/A-Z/a-z/;
    $texts[$doc_id] = $text;
    while ($text =~ /([a-z0-9]+)/g) {
        my $term = $1;
        my $prev = $last_seen{$term};
        next if defined($prev) && $prev == $doc_id;
        $last_seen{$term} = $doc_id;
        if (exists $bits{$term}) {
            vec($bits{$term}, $doc_id, 1) = 1;
        } else {
            my $arr = $post{$term};
            if (defined($arr) && @$arr >= $BIG_DF) {
                my $b = '';
                vec($b, $_, 1) = 1 for @$arr;
                vec($b, $doc_id, 1) = 1;
                $bits{$term} = $b;
                delete $post{$term};
            } else {
                push @{$post{$term}}, $doc_id;
            }
        }
    }
    $doc_id++;
}
close $docs;
%last_seen = ();
my $N = $doc_id;
my $BLEN = int(($N + 7) / 8);

# Pad every bitset to the same width so C-level string bitwise ops align.
for my $term (keys %bits) {
    my $b = $bits{$term};
    $bits{$term} = $b . "\0" x ($BLEN - length($b)) if length($b) < $BLEN;
}
my %small;       # term => packed little-endian uint32 ascending doc ids
my %small_bits;  # on-demand bitset cache for rare terms (bounded)
my $small_cache_bytes = 0;
my $SMALL_CACHE_LIMIT = 96 * 1024 * 1024;

for my $term (keys %post) {
    $small{$term} = pack('V*', @{$post{$term}});
}
%post = ();

# 16-bit lookup tables for count / sum accounting on 32-bit words of the bitset.
my @POP16 = (0) x 65536;
my @IDX16 = (0) x 65536;
my @BITPOS16 = (0) x 65536;
for my $b (0 .. 15) {
    $BITPOS16[1 << $b] = $b;
}
for my $v (1 .. 65535) {
    my $lsb = $v & -$v;
    my $bit = $BITPOS16[$lsb];
    my $rest = $v ^ $lsb;
    $POP16[$v] = $POP16[$rest] + 1;
    $IDX16[$v] = $IDX16[$rest] + $bit;
}
sub lsb_pos32 {
    my ($lsb) = @_;
    return $lsb > 65535 ? 16 + $BITPOS16[$lsb >> 16] : $BITPOS16[$lsb];
}
my $PAD = (4 - ($BLEN & 3)) & 3;
my $LAST_MASK = ($N & 31) ? ((1 << ($N & 31)) - 1) : 0xffffffff;

sub term_bits {
    my ($term) = @_;
    return $bits{$term} if exists $bits{$term};
    my $packed = $small{$term};
    return undef unless defined $packed;
    return $small_bits{$term} if exists $small_bits{$term};
    my $b = '';
    vec($b, $_, 1) = 1 for unpack('V*', $packed);
    $b .= "\0" x ($BLEN - length($b));
    if ($small_cache_bytes < $SMALL_CACHE_LIMIT) {
        $small_bits{$term} = $b;
        $small_cache_bytes += $BLEN;
    }
    return $b;
}

sub format_bits {
    my ($res) = @_;
    return "0 0\n" if $res eq "\0" x $BLEN;
    my @words = unpack('V*', $res . ("\0" x $PAD));
    $words[-1] &= $LAST_MASK;
    my ($count, $sum, @top) = (0, 0);
    for my $i (0 .. $#words) {
        my $v = $words[$i];
        next unless $v;
        my $lo = $v & 0xffff;
        my $hi = $v >> 16;
        my $c = $POP16[$lo] + $POP16[$hi];
        $count += $c;
        $sum += 32 * $i * $c + $IDX16[$lo] + 16 * $POP16[$hi] + $IDX16[$hi];
        if (@top < 10) {
            for my $pair ([$lo, 0], [$hi, 16]) {
                my ($half, $off) = @$pair;
                while ($half && @top < 10) {
                    my $lsb = $half & -$half;
                    push @top, 32 * $i + $off + $BITPOS16[$lsb];
                    $half ^= $lsb;
                }
                last if @top >= 10;
            }
        }
    }
    return join(' ', $count, $sum, @top) . "\n";
}

sub run_bool {
    my ($words, $cache) = @_;
    my $res = $cache->{$words->[0]} ||= term_bits($words->[0]) // ("\0" x $BLEN);
    my $i = 1;
    while ($i + 1 <= $#$words) {
        my ($op, $term) = ($words->[$i], $words->[$i + 1]);
        my $b = $cache->{$term} ||= term_bits($term) // ("\0" x $BLEN);
        if ($op eq 'AND') {
            $res = $res & $b;
        } elsif ($op eq 'OR') {
            $res = $res | $b;
        } elsif ($op eq 'NOT') {
            $res = $res & ~$b;
        } else {
            die "unknown operator $op\n";
        }
        $i += 2;
    }
    return $res;
}

sub run_phrase {
    my ($terms, $cache) = @_;
    my $k = scalar @$terms;
    my $cand = $cache->{$terms->[0]} ||= term_bits($terms->[0]) // ("\0" x $BLEN);
    for my $term (@$terms[1 .. $k - 1]) {
        my $b = $cache->{$term} ||= term_bits($term) // ("\0" x $BLEN);
        $cand = $cand & $b;
        last if $cand eq "\0" x $BLEN;
    }
    return "\0" x $BLEN if $cand eq "\0" x $BLEN;
    my @words = unpack('V*', $cand . ("\0" x $PAD));
    $words[-1] &= $LAST_MASK;
    my $res = '';
    for my $i (0 .. $#words) {
        my $v = $words[$i];
        next unless $v;
        while ($v) {
            my $lsb = $v & -$v;
            my $d = 32 * $i + lsb_pos32($lsb);
            my @tokens = ($texts[$d] =~ /([a-z0-9]+)/g);
            for my $p (0 .. $#tokens - $k + 1) {
                my $ok = 1;
                for my $j (0 .. $k - 1) {
                    if ($tokens[$p + $j] ne $terms->[$j]) {
                        $ok = 0;
                        last;
                    }
                }
                if ($ok) {
                    vec($res, $d, 1) = 1;
                    last;
                }
            }
            $v ^= $lsb;
        }
    }
    return $res . "\0" x ($BLEN - length($res));
}

open(my $queries, '<', "$data_dir/queries.txt") or die "open queries.txt: $!\n";
binmode($queries);
open(my $out, '>', "$out_dir/results.txt") or die "open results.txt: $!\n";
binmode($out);

my $ZERO = "\0" x $BLEN;
while (my $line = <$queries>) {
    $line =~ s/\n\z//;
    my ($kind, $rest) = split / /, $line, 2;
    my %cache;
    if ($kind eq 'BOOL') {
        print $out format_bits(run_bool([split / /, $rest], \%cache));
    } elsif ($kind eq 'PHRASE') {
        die "bad phrase query\n" unless defined $rest && $rest =~ /\A"(.*)"\z/;
        print $out format_bits(run_phrase([split / /, $1], \%cache));
    } else {
        die "bad query\n";
    }
}
close $queries;
close $out;
exit 0;
