% Speed Demon II practice — Track A (Ingest) in ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/a_ingest.pl -g main -t halt -- <data_dir> <out_dir>
%
% Reads <data_dir>/requests.log and writes <out_dir>/summary.txt, byte-for-byte
% equivalent to the official naive reference (reference/a_ingest.py):
%   * hour bucket = fixed-width ISO-8601 prefix ts[0:13] . ":00:00Z"
%   * 5xx = 500 <= integer(status) <= 599
%   * nearest-rank percentiles: rank = (p*n + 99) // 100, 1-indexed
%   * order: keysort on the (Hour, Endpoint) pair term agrees with Python's
%     tuple order (Hour asc, then Endpoint in bytewise ASCII order)
%
% Strategy: read rows as Key-Value pairs, keysort/2 in C, group_pairs_by_key/2
% in one linear pass, then msort/2 each group's latencies numerically.
%
% Toolchain note (2026-12-27): this is a practice-repo artefact only. The 2027
% race images (pinned, built from source) are published 2027-01-27; nothing here
% may be pushed to the 2027 car repository before the kickoff.

:- use_module(library(pairs)).

main :-
    current_prolog_flag(argv, [DataDir, OutDir]),
    !,
    atomic_list_concat([DataDir, '/requests.log'], InPath),
    atomic_list_concat([OutDir, '/summary.txt'], OutPath),
    open(InPath, read, In, [encoding(utf8)]),
    read_rows(In, Rows),
    close(In),
    keysort(Rows, Sorted),
    group_pairs_by_key(Sorted, Groups),
    open(OutPath, write, Out, [encoding(utf8)]),
    forall(member((Hour-Endpoint)-LatErrs, Groups),
           emit_group(Out, Hour, Endpoint, LatErrs)),
    close(Out).
main :-
    writeln(user_error, 'usage: a_ingest.pl <data_dir> <out_dir>'),
    halt(1).

read_rows(In, Rows) :-
    read_line_to_string(In, Line),
    (   Line == end_of_file
    ->  Rows = []
    ;   (   parse_line(Line, Row)
        ->  Rows = [Row|Tail]
        ;   Rows = Tail
        ),
        read_rows(In, Tail)
    ).

parse_line(Line, (Hour-Endpoint)-(Lat-Err)) :-
    split_string(Line, " ", " ", [TS, _Method, Endpoint, Status, LatStr]),
    sub_string(TS, 0, 13, _, Prefix),
    string_concat(Prefix, ":00:00Z", Hour),
    number_string(Lat, LatStr),
    number_string(St, Status),
    (   St >= 500, St =< 599
    ->  Err = 1
    ;   Err = 0
    ).

emit_group(Out, Hour, Endpoint, LatErrs) :-
    findall(Lat, member(Lat-_, LatErrs), Lats),
    msort(Lats, Sorted),
    length(Sorted, N),
    findall(Err, member(_-Err, LatErrs), ErrList),
    sum_list(ErrList, ErrTotal),
    percentile(Sorted, N, 50, P50),
    percentile(Sorted, N, 95, P95),
    percentile(Sorted, N, 99, P99),
    PPM is ErrTotal * 1000000 // N,
    format(Out, "~s ~s ~d ~d ~d ~d ~d ~d~n",
           [Hour, Endpoint, N, P50, P95, P99, ErrTotal, PPM]).

percentile(Sorted, N, P, Val) :-
    Rank is (P * N + 99) // 100,
    Idx is Rank - 1,
    nth0(Idx, Sorted, Val).
