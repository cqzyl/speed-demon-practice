% Speed Demon II practice — Track B (Index) in ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/b_index.pl -g main -t halt -- <data_dir> <out_dir>
%
% Reads <data_dir>/docs.txt and <data_dir>/queries.txt, writes
% <out_dir>/results.txt byte-for-byte equivalent to track-b/b_index.py:
%   * token = maximal run of ASCII [a-z0-9] after ASCII-lowercasing bytes;
%     every byte/codepoint >= 0x80 is a separator
%   * BOOL: t1 OP t2 OP t3 ... applied left to right (AND / OR / NOT)
%   * PHRASE: docs with every term, then exact consecutive-token scan
%   * result line: count, sum of ids, then up to 10 smallest ids ascending
%
% Strategy: one pass over docs.txt building (Term-DocId) pairs and storing each
% lowercased text; keysort/2 + group_pairs_by_key/2 in C builds sorted postings
% lists once, asserted as postings(Term, SortedIds) for indexed lookup. Boolean
% and phrase candidate sets then use ordsets operations on those sorted lists.
%
% Toolchain note (2026-12-27): this is a practice-repo artefact only. The 2027
% race images (pinned, built from source) are published 2027-01-27; nothing here
% may be pushed to the 2027 car repository before the kickoff.

:- use_module(library(pairs)).
:- use_module(library(ordsets)).

:- dynamic postings/2.
:- dynamic doc_text/2.

main :-
    writeln(user_error, 'stage:start'),
    current_prolog_flag(argv, [DataDir, OutDir]),
    !,
    writeln(user_error, 'stage:argv'),
    atomic_list_concat([DataDir, '/docs.txt'], DocsPath),
    atomic_list_concat([DataDir, '/queries.txt'], QueriesPath),
    atomic_list_concat([OutDir, '/results.txt'], OutPath),
    open(DocsPath, read, DocsIn, [encoding(utf8)]),
    nb_setval(last_step, open),
    catch(( read_docs(DocsIn, 0, _Pairs0, Pairs)
          ->  true
          ;   nb_getval(last_step, Step),
              format(user_error, 'FAIL_AT ~w~n', [Step]),
              fail
          ),
          Err,
          ( print_message(error, Err),
            writeln(user_error, 'stage:read_docs_exception'),
            fail
          )),
    close(DocsIn),
    writeln(user_error, 'stage:docs'),
    keysort(Pairs, Sorted),
    group_pairs_by_key(Sorted, Groups),
    forall(member(Term-Ids, Groups), assertz(postings(Term, Ids))),
    open(QueriesPath, read, QIn, [encoding(utf8)]),
    open(OutPath, write, Out, [encoding(utf8)]),
    run_queries(QIn, Out),
    close(QIn),
    close(Out).
main :-
    writeln(user_error, 'usage: b_index.pl <data_dir> <out_dir>'),
    halt(1).

read_docs(In, DocId, Pairs0, Pairs) :-
    nb_setval(last_step, read_line),
    read_line_to_string(In, Line),
    (   Line == end_of_file
    ->  Pairs0 = Pairs
    ;   nb_setval(last_step, split_id),
        split_id_text(Line, IdCodes, Text),
        nb_setval(last_step, number_codes),
        number_codes(Expected, IdCodes),
        (   Expected =:= DocId
        ->  true
        ;   format(user_error, 'doc id out of order at ~d~n', [DocId]), halt(1)
        ),
        nb_setval(last_step, lower),
        string_lower_ascii(Text, Lower),
        nb_setval(last_step, assert_doc),
        assertz(doc_text(DocId, Lower)),
        nb_setval(last_step, tokenize),
        tokenize(Lower, Tokens),
        nb_setval(last_step, sort),
        sort(Tokens, Unique),
        nb_setval(last_step, pairs),
        pairs_for_doc(Unique, DocId, Pairs0, Pairs1),
        nb_setval(last_step, recurse),
        Next is DocId + 1,
        read_docs(In, Next, Pairs1, Pairs)
    ).

split_id_text(Line, IdCodes, Text) :-
    string_codes(Line, Codes),
    append(IdCodes, [9|Rest], Codes),
    !,
    string_codes(Text, Rest).

% ASCII-only lowercasing: codepoints >= 0x80 are kept unchanged (separators).
string_lower_ascii(In, Out) :-
    string_codes(In, Codes),
    maplist(lower_code, Codes, OutCodes),
    string_codes(Out, OutCodes).

lower_code(C, L) :- C >= 65, C =< 90, !, L is C + 32.
lower_code(C, C).

tokenize(Text, Tokens) :-
    nb_setval(last_step, tok_codes),
    string_codes(Text, Codes),
    nb_setval(last_step, tok_loop),
    tok_loop(Codes, [], Tokens).

tok_loop([], Cur, Tokens) :-
    nb_setval(last_step, tok_flush_final),
    flush_token(Cur, Tokens).
tok_loop([C|Cs], Cur, Tokens) :-
    (   token_code(C, T)
    ->  tok_loop(Cs, [T|Cur], Tokens)
    ;   nb_setval(last_step, tok_flush_mid),
        flush_token(Cur, Rest),
        tok_loop(Cs, [], Rest)
    ).

token_code(C, C) :- C >= 97, C =< 122.
token_code(C, C) :- C >= 48, C =< 57.
token_code(C, L) :- C >= 65, C =< 90, L is C + 32.

flush_token([], []) :- !.
flush_token(Cur, [A]) :-
    nb_setval(last_step, tok_reverse),
    reverse(Cur, RC),
    nb_setval(last_step, tok_atom_codes),
    (   atom_codes(A, RC)
    ->  true
    ;   length(RC, Len),
        format(user_error, 'ATOM_FAIL cur=~w len=~w rc=~w~n', [Cur, Len, RC]),
        fail
    ).

pairs_for_doc([], _, Tail, Tail).
pairs_for_doc([T|Ts], DocId, [T-DocId|L0], L) :-
    pairs_for_doc(Ts, DocId, L0, L).

get_postings(Term, Ids) :-
    postings(Term, Ids),
    !.
get_postings(_, []).

run_queries(In, Out) :-
    read_line_to_string(In, Line),
    (   Line == end_of_file
    ->  true
    ;   answer_line(Line, Out),
        run_queries(In, Out)
    ).

answer_line(Line, Out) :-
    split_kind_rest(Line, Kind, Rest),
    (   Kind == 'BOOL'
    ->  split_string(Rest, " ", " ", WordStrings),
        maplist(atom_string, Words, WordStrings),
        eval_bool(Words, Ids),
        emit_result(Out, Ids)
    ;   Kind == 'PHRASE'
    ->  phrase_terms(Rest, Terms),
        run_phrase(Terms, Ids),
        emit_result(Out, Ids)
    ;   format(user_error, 'bad query ~q~n', [Line]), halt(1)
    ).

split_kind_rest(Line, Kind, Rest) :-
    string_codes(Line, Codes),
    append(KCodes, [32|RCodes], Codes),
    !,
    atom_codes(Kind, KCodes),
    string_codes(Rest, RCodes).

phrase_terms(Rest, Terms) :-
    string_codes(Rest, [34|Tail0]),
    reverse(Tail0, [34|Tail1]),
    reverse(Tail1, InnerCodes),
    string_codes(Inner, InnerCodes),
    split_string(Inner, " ", " ", StrTerms),
    maplist(atom_string, Terms, StrTerms).

eval_bool([T|Rest], Result) :-
    get_postings(T, R0),
    eval_ops(Rest, R0, Result).

eval_ops([], R, R).
eval_ops([Op, T|Rest], R0, Result) :-
    get_postings(T, P),
    (   Op == 'AND'
    ->  ord_intersection(R0, P, R1)
    ;   Op == 'OR'
    ->  ord_union(R0, P, R1)
    ;   Op == 'NOT'
    ->  ord_subtract(R0, P, R1)
    ;   format(user_error, 'unknown operator ~q~n', [Op]), halt(1)
    ),
    eval_ops(Rest, R1, Result).

run_phrase([First|More], Hits) :-
    get_postings(First, C0),
    intersect_postings(More, C0, Candidates),
    length([First|More], K),
    findall(D, (member(D, Candidates), phrase_in_doc(D, [First|More], K)), Hits).

intersect_postings([], C, C).
intersect_postings([T|Ts], C0, C) :-
    get_postings(T, P),
    ord_intersection(C0, P, C1),
    intersect_postings(Ts, C1, C).

phrase_in_doc(D, Terms, K) :-
    doc_text(D, Text),
    tokenize(Text, Tokens),
    has_seq(Tokens, Terms, K).

has_seq(Tokens, Terms, _K) :-
    append(Terms, _, Tokens),
    !.
has_seq([_|Rest], Terms, K) :-
    length(Rest, L),
    L >= K,
    has_seq(Rest, Terms, K).

emit_result(Out, Ids) :-
    length(Ids, Count),
    sum_list(Ids, Sum),
    first_n(Ids, 10, Top),
    atomic_list_concat([Count, Sum|Top], ' ', Line),
    writeln(Out, Line).

first_n([], _, []).
first_n(_, 0, []).
first_n([X|Xs], N, [X|Rest]) :-
    N > 0,
    N1 is N - 1,
    first_n(Xs, N1, Rest).
