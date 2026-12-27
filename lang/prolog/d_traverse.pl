% Speed Demon II practice — Track D (Traverse) in ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/d_traverse.pl -g main -t halt -- <data_dir> <out_dir>
%
% Reads <data_dir>/graph.txt and queries.txt, writes distances.txt byte-for-byte
% equivalent to track-d/d_traverse.py: shortest directed path length per query,
% or -1 when unreachable.
%
% Strategy: forward-star adjacency in mutable compound terms (nb_setarg/3), plus
% per-query Dijkstra with a binary heap and generation-stamped distance array.
% Because each node settles once, total heap pushes over a query are <= M + 1.

:- use_module(library(readutil)).

main :-
    current_prolog_flag(argv, [DataDir, OutDir]),
    !,
    atom_concat(DataDir, '/graph.txt', GraphPath),
    atom_concat(DataDir, '/queries.txt', QueryPath),
    atom_concat(OutDir, '/distances.txt', OutPath),
    load_graph(GraphPath, N, M, Head, To, Wt, Nxt),
    format(user_error, 'STAGE_PD graph n=~w m=~w~n', [N, M]),
    load_queries(QueryPath, Queries),
    length(Queries, NQ),
    format(user_error, 'STAGE_PD queries=~w~n', [NQ]),
    functor(Dist, dist, N),
    functor(GenArr, gen, N),
    M1 is M + 1,
    functor(HD, hd, M1),
    functor(HU, hu, M1),
    init_zeros(N, Dist, 0),
    init_zeros(N, GenArr, 0),
    run_queries(Queries, 1, 0, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, Answers),
    length(Answers, NA),
    format(user_error, 'STAGE_PD answers=~w~n', [NA]),
    ( nth1(12, Answers, A12) -> format(user_error, 'STAGE_PD ans12=~w~n', [A12]) ; true ),
    setup_call_cleanup(
        open(OutPath, write, Out),
        forall(member(A, Answers), writeln(Out, A)),
        close(Out)
    ).

init_zeros(I, Arr, Val) :-
    ( I =< 0 -> true
    ; nb_setarg(I, Arr, Val), I1 is I - 1, init_zeros(I1, Arr, Val)
    ).

read_nm(Stream, N, M) :-
    read_line_to_codes(Stream, Codes),
    Codes \== end_of_file,
    split_codes_ints(Codes, [N, M]).

% Parse a line of whitespace-separated non-negative integers.
split_codes_ints(Codes, Ints) :-
    skip_spaces(Codes, Rest),
    ( Rest == [] -> Ints = []
    ; take_digits(Rest, Digits, Tail),
      number_codes(Num, Digits),
      Ints = [Num|More],
      split_codes_ints(Tail, More)
    ).

skip_spaces([C|Cs], Rest) :-
    ( C =:= 32 ; C =:= 9 ; C =:= 10 ; C =:= 13 ),
    !,
    skip_spaces(Cs, Rest).
skip_spaces(Cs, Cs).

take_digits([C|Cs], [C|Ds], Tail) :-
    C >= 48, C =< 57,
    !,
    take_digits(Cs, Ds, Tail).
take_digits(Cs, [], Cs).

load_graph(Path, N, M, Head, To, Wt, Nxt) :-
    setup_call_cleanup(
        open(Path, read, S),
        ( read_nm(S, N, M),
          functor(Head, head, N),
          functor(To, to, M),
          functor(Wt, wt, M),
          functor(Nxt, nxt, M),
          init_zeros(N, Head, -1),
          fill_edges(S, 0, M, Head, To, Wt, Nxt)
        ),
        close(S)
    ).

fill_edges(_S, E, M, _, _, _, _) :-
    E >= M,
    !.
fill_edges(S, E, M, Head, To, Wt, Nxt) :-
    read_line_to_codes(S, Codes),
    Codes \== end_of_file,
    split_codes_ints(Codes, [U, V, W]),
    E1 is E + 1,
    UIdx is U + 1,
    arg(UIdx, Head, Old),
    nb_setarg(E1, To, V),
    nb_setarg(E1, Wt, W),
    nb_setarg(E1, Nxt, Old),
    nb_setarg(UIdx, Head, E),
    E2 is E + 1,
    fill_edges(S, E2, M, Head, To, Wt, Nxt).

load_queries(Path, Queries) :-
    setup_call_cleanup(
        open(Path, read, S),
        read_query_lines(S, Queries),
        close(S)
    ).

read_query_lines(S, Queries) :-
    read_line_to_codes(S, Codes),
    ( Codes == end_of_file
    -> Queries = []
    ;  split_codes_ints(Codes, [QFrom, QTo]),
       Queries = [q(QFrom, QTo)|Rest],
       read_query_lines(S, Rest)
    ).

run_queries([], _, _, _, _, _, _, _, _, _, _, []).
run_queries([q(S, T)|Qs], QI, Gen0, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, [Ans|Rest]) :-
    ( catch(dijkstra(S, T, Gen0, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, Ans, Gen1),
            E,
            ( format(user_error, 'STAGE_PD EXC q=~w s=~w t=~w ~w~n', [QI, S, T, E]),
              halt(2) ))
    ->  true
    ;   format(user_error, 'STAGE_PD FAIL q=~w s=~w t=~w gen=~w~n', [QI, S, T, Gen0]),
        halt(3)
    ),
    QI1 is QI + 1,
    run_queries(Qs, QI1, Gen1, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, Rest).

dijkstra(S, T, Gen0, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, Ans, Gen) :-
    Gen is Gen0 + 1,
    SIdx is S + 1,
    nb_setarg(SIdx, Dist, 0),
    nb_setarg(SIdx, GenArr, Gen),
    nb_setarg(1, HD, 0),
    nb_setarg(1, HU, S),
    loop(1, Gen, T, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, -1, Ans).

loop(HN0, _, _, _, _, _, _, _, _, _, _, Ans, Ans) :-
    HN0 =< 0,
    !.
loop(HN0, Gen, T, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, _, Ans) :-
    heap_pop(HN0, HD, HU, HN1, D, U),
    UIdx is U + 1,
    arg(UIdx, GenArr, Seen),
    arg(UIdx, Dist, DU),
    ( Seen =:= Gen, D =< DU ->
        ( U =:= T ->
            Ans = D
        ;   arg(UIdx, Head, EI),
            scan_edges(EI, D, Gen, To, Wt, Nxt, Dist, GenArr, HD, HU, HN1, HN2),
            loop(HN2, Gen, T, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, -1, Ans)
        )
    ;   loop(HN1, Gen, T, Head, To, Wt, Nxt, Dist, GenArr, HD, HU, -1, Ans)
    ).

scan_edges(EI, _, _, _, _, _, _, _, _, _, HN, HN) :-
    EI < 0,
    !.
scan_edges(EI, D, Gen, To, Wt, Nxt, Dist, GenArr, HD, HU, HN0, HN) :-
    EIdx is EI + 1,
    arg(EIdx, To, V),
    arg(EIdx, Wt, W),
    ND is D + W,
    VIdx is V + 1,
    arg(VIdx, GenArr, VGen),
    arg(VIdx, Dist, VD),
    ( VGen =:= Gen, ND >= VD ->
        HN1 = HN0
    ;   nb_setarg(VIdx, GenArr, Gen),
        nb_setarg(VIdx, Dist, ND),
        heap_push(ND, V, HN0, HD, HU, HN1)
    ),
    arg(EIdx, Nxt, NextEI),
    scan_edges(NextEI, D, Gen, To, Wt, Nxt, Dist, GenArr, HD, HU, HN1, HN).

heap_pop(HN0, HD, HU, HN, D, U) :-
    arg(1, HD, D),
    arg(1, HU, U),
    arg(HN0, HD, LD),
    arg(HN0, HU, LU),
    nb_setarg(1, HD, LD),
    nb_setarg(1, HU, LU),
    HN is HN0 - 1,
    ( HN > 0 -> sift_down(1, HN, HD, HU) ; true ).

sift_down(I, HN, HD, HU) :-
    L is I * 2,
    ( L > HN ->
        true
    ;   R is L + 1,
        ( R =< HN ->
            arg(R, HD, RD), arg(L, HD, LD),
            ( RD < LD -> C = R ; C = L )
        ;   C = L
        ),
        arg(I, HD, PD), arg(C, HD, CD),
        ( CD >= PD ->
            true
        ;   swap(HD, HU, I, C),
            sift_down(C, HN, HD, HU)
        )
    ).

heap_push(D, U, HN0, HD, HU, HN) :-
    HN is HN0 + 1,
    nb_setarg(HN, HD, D),
    nb_setarg(HN, HU, U),
    sift_up(HN, HD, HU).

sift_up(I, HD, HU) :-
    ( I =< 1 ->
        true
    ;   P is I // 2,
        arg(P, HD, PD), arg(I, HD, CD),
        ( PD =< CD -> true ; swap(HD, HU, I, P), sift_up(P, HD, HU) )
    ).

swap(HD, HU, I, J) :-
    arg(I, HD, A), arg(J, HD, B),
    nb_setarg(I, HD, B), nb_setarg(J, HD, A),
    arg(I, HU, X), arg(J, HU, Y),
    nb_setarg(I, HU, Y), nb_setarg(J, HU, X).
