% Speed Demon II practice — Track C (Join) in pure ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/c_join_pure.pl -g main -t halt -- <data_dir> <out_dir>
%
% Foreign-library-free fallback for official images that ban Prolog foreign
% libraries (2027 rules: "Prolog: SWI-Prolog. Banned: other Prologs, foreign
% libraries"). Only library(assoc) (pure Prolog) is loaded. The 19.8 MB CSV
% buffer is read once in octet mode and scanned by a single deterministic,
% tail-recursive per-byte state machine; each field is accumulated as a short
% reversed code list (O(1) per byte, no string copying on the hot path).

:- use_module(library(assoc)).

% Keep stack headroom for GC; the scanner itself is O(1) stack once all
% choicepoints are cut so LCO applies to parse_records/8.
:- set_prolog_flag(stack_limit, 2_147_483_648).

main :-
    ( catch(main_body, E, (print_message(error, E), halt(1)))
    -> true
    ;  format(user_error, 'STAGE_PURE GOAL_FAILED~n', []),
       halt(1)
    ).

main_body :-
    get_time(T0),
    nb_setval(pure_t0, T0),
    current_prolog_flag(argv, [DataDir, OutDir]),
    !,
    atom_concat(DataDir, '/regions.csv', RegionsPath),
    atom_concat(DataDir, '/records.csv', RecordsPath),
    atom_concat(OutDir, '/aggregates.txt', OutPath),
    load_regions(RegionsPath, Regions),
    assoc_to_list(Regions, RegionPairs),
    length(RegionPairs, NR),
    format(user_error, 'STAGE_PURE regions=~w~n', [NR]),
    read_file_to_string(RecordsPath, Buf, [encoding(octet)]),
    string_codes(Buf, Codes),
    length(Codes, Len),
    format(user_error, 'STAGE_PURE buf=~w~n', [Len]),
    TblSize = 65536,
    functor(CtryTbl, ctry, TblSize),
    init_nil(TblSize, CtryTbl),
    SeenSize = 1048576,
    functor(SeenTbl, seen, SeenSize),
    init_nil(SeenSize, SeenTbl),
    strip_bom(Codes, C0),
    parse_records(C0, true, Regions, CtryTbl, SeenTbl, SeenSize, 0, NRec),
    get_time(T1), D1 is T1 - T0,
    format(user_error, 'STAGE_PURE records=~w processed in ~2f s~n', [NRec, D1]),
    collect_countries(TblSize, CtryTbl, 1, [], Pairs0),
    keysort(Pairs0, Pairs),
    setup_call_cleanup(
        open(OutPath, write, Out, [encoding(octet)]),
        forall(member(Key-Acc, Pairs), emit_line(Out, Key, Acc)),
        close(Out)
    ),
    get_time(T2), D2 is T2 - T0,
    format(user_error, 'STAGE_PURE done in ~2f s~n', [D2]).

load_regions(Path, Regions) :-
    read_file_to_string(Path, S, [encoding(octet)]),
    split_string(S, "\n", "\r", Lines),
    Lines = [Header|Rows],
    Header = "region_id,country",
    empty_assoc(E0),
    foldl(add_region, Rows, E0, Regions).

add_region(Line, A0, A) :-
    ( Line = "" -> A = A0
    ; split_string(Line, ",", "", [RidS, Country]),
      number_string(Rid, RidS),
      put_assoc(Rid, A0, Country, A)
    ).

new_acc(Acc) :-
    Acc = agg(0, 0, 0, 0, 0, 0, 0, 0),
    nb_setarg(1, Acc, 0), nb_setarg(2, Acc, 0), nb_setarg(3, Acc, 0),
    nb_setarg(4, Acc, 0), nb_setarg(5, Acc, 0), nb_setarg(6, Acc, 0),
    nb_setarg(7, Acc, 0), nb_setarg(8, Acc, 0).

init_nil(I, Tbl) :-
    ( I =< 0 -> true
    ; nb_setarg(I, Tbl, []), I1 is I - 1, init_nil(I1, Tbl)
    ).

strip_bom([239,187,191|T], T) :- !.
strip_bom(C, C).

% At the start of every record strip an optional U+FEFF BOM (UTF-8 octets).
strip_record_bom([239,187,191|T], T) :- !.
strip_record_bom(C, C).

% A trailing CR/LF terminator may leave an empty line before EOF; skip it.
parse_records([10|T], IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N) :- !,
    parse_records(T, IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N).
parse_records([13,10|T], IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N) :- !,
    parse_records(T, IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N).
parse_records([13|T], IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N) :- !,
    parse_records(T, IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N).
parse_records([], _, _, _, _, _, N, N) :- !.
parse_records(Codes0, IsHeader, Regions, CtryTbl, SeenTbl, SeenSize, N0, N) :-
    !,
    strip_record_bom(Codes0, Codes),
    ( IsHeader == true ->
        skip_line(Codes, Rest),
        parse_records(Rest, false, Regions, CtryTbl, SeenTbl, SeenSize, N0, N)
    ;   ( parse_fields(Codes, F1L, F2L, F3L, F4L, F5L, Rest)
        ->  true
        ;   format(user_error, 'STAGE_PURE FIELDS_FAIL rec=~w head=~q~n',
                   [N0, Codes]),
            halt(4)
        ),
        string_codes(IdRaw, F1L),
        string_codes(NameS, F2L),
        string_codes(NoteS, F3L),
        string_codes(RidS, F4L),
        string_codes(AmtS, F5L),
        ( catch(consume_fields(IdRaw, NameS, NoteS, RidS, AmtS,
                               Regions, CtryTbl, SeenTbl, SeenSize), E,
                ( format(user_error, 'STAGE_PURE CONSUME_EXC rec=~w ~w ~q~n',
                         [N0, E, [IdRaw, NameS, NoteS, RidS, AmtS]]),
                  halt(5) ))
        ->  true
        ;   format(user_error, 'STAGE_PURE CONSUME_FAIL rec=~w ~q~n',
                   [N0, [IdRaw, NameS, NoteS, RidS, AmtS]]),
            halt(6)
        ),
        N1 is N0 + 1,
        ( N1 mod 25000 =:= 0
        -> nb_getval(pure_t0, T0), get_time(T), Elapsed is T - T0,
           format(user_error, 'STAGE_PURE progress=~w elapsed=~2f~n', [N1, Elapsed])
        ;  true
        ),
        parse_records(Rest, false, Regions, CtryTbl, SeenTbl, SeenSize, N1, N)
    ).

skip_line([], []) :- !.
skip_line([10|T], T) :- !.
skip_line([13,10|T], T) :- !.
skip_line([13|T], T) :- !.
skip_line([_|T], Rest) :- !, skip_line(T, Rest).

% Five CSV fields separated by commas, terminated by CR/LF/CRLF or EOF.
parse_fields(Codes, F1, F2, F3, F4, F5, Rest) :-
    !,
    read_field(Codes, F1, C1),
    expect_comma(C1, C2),
    read_field(C2, F2, C3),
    expect_comma(C3, C4),
    read_field(C4, F3, C5),
    expect_comma(C5, C6),
    read_field(C6, F4, C7),
    expect_comma(C7, C8),
    read_field(C8, F5, C9),
    skip_term(C9, Rest).

expect_comma([44|T], T) :- !.
expect_comma(T, T).

skip_term([13,10|T], T) :- !.
skip_term([10|T], T) :- !.
skip_term([13|T], T) :- !.
skip_term(T, T).

% Quoted fields allow bare LF/CR and decode "" escapes; unquoted fields stop
% at the next comma or record terminator.
read_field([34|T], Field, Rest) :- !,
    read_q_body(T, [], Field, Rest).
read_field(Codes, Field, Rest) :-
    !,
    read_unq(Codes, [], Rev, Rest),
    reverse(Rev, Field).

read_q_body([34,34|T], Acc, Field, Rest) :- !,
    read_q_body(T, [34|Acc], Field, Rest).
read_q_body([34|T], Acc, Field, Rest) :- !,
    reverse(Acc, Field),
    Rest = T.
read_q_body([C|T], Acc, Field, Rest) :- !,
    read_q_body(T, [C|Acc], Field, Rest).

% Leave the comma in Rest so expect_comma/2 handles the separator uniformly
% for both quoted and unquoted fields.
read_unq([44|T], Acc, Acc, [44|T]) :- !.
read_unq([10|T], Acc, Acc, [10|T]) :- !.
read_unq([13|T], Acc, Acc, [13|T]) :- !.
read_unq([], Acc, Acc, []) :- !.
read_unq([C|T], Acc, Out, Rest) :- !,
    read_unq(T, [C|Acc], Out, Rest).

consume_fields(IdRaw0, NameS, NoteS, RidS, AmtS,
               Regions, CtryTbl, SeenTbl, SeenSize) :-
    strip_bom_field(IdRaw0, IdS),
    number_string(Id, IdS),
    number_string(Rid, RidS),
    parse_cents(AmtS, Cents),
    ( get_assoc(Rid, Regions, Country) -> true ; Country = "_UNMATCHED" ),
    term_hash(Country, CH),
    CIdx is (CH mod 65536) + 1,
    arg(CIdx, CtryTbl, CChain),
    ( lookup_acc(CChain, Country, Acc) -> true
    ; new_acc(Acc0),
      nb_setarg(CIdx, CtryTbl, [Country-Acc0|CChain]),
      arg(CIdx, CtryTbl, StoredChain),
      lookup_acc(StoredChain, Country, Acc)
    ),
    arg(1, Acc, Cnt0), Cnt is Cnt0 + 1, nb_setarg(1, Acc, Cnt),
    arg(2, Acc, Sum0), Sum is Sum0 + Id, nb_setarg(2, Acc, Sum),
    arg(3, Acc, Amt0), Amt is Amt0 + Cents, nb_setarg(3, Acc, Amt),
    arg(4, Acc, Mn0), ( Cnt =:= 1 -> Mn = Cents ; Mn is min(Mn0, Cents) ),
    nb_setarg(4, Acc, Mn),
    arg(5, Acc, Mx0), ( Cnt =:= 1 -> Mx = Cents ; Mx is max(Mx0, Cents) ),
    nb_setarg(5, Acc, Mx),
    term_hash(Country-NameS, H),
    BIdx is (H mod SeenSize) + 1,
    arg(BIdx, SeenTbl, Chain),
    ( memberchk(Country-NameS, Chain) -> true
    ; nb_setarg(BIdx, SeenTbl, [Country-NameS|Chain]),
      arg(6, Acc, Nd0), Nd is Nd0 + 1, nb_setarg(6, Acc, Nd)
    ),
    string_length(NameS, NL),
    string_length(NoteS, NTL),
    arg(7, Acc, NB0), NB is NB0 + NL, nb_setarg(7, Acc, NB),
    arg(8, Acc, NT0), NT is NT0 + NTL, nb_setarg(8, Acc, NT).

lookup_acc([Key-Acc|_], Key, Acc) :- !.
lookup_acc([_|T], Key, Acc) :- lookup_acc(T, Key, Acc).

strip_bom_field(S, Out) :-
    ( string_code(1, S, 239), string_code(2, S, 187), string_code(3, S, 191)
    -> string_length(S, SL), RestLen is SL - 3,
       sub_string(S, 3, RestLen, 0, Out)
    ;   Out = S
    ).

parse_cents(S, Cents) :-
    string_codes(S, Codes),
    ( Codes = [45|Rest] -> Neg = true ; Rest = Codes, Neg = false ),
    append(WholeCodes, [46|FracCodes], Rest),
    FracCodes = [F1, F2],
    !,
    F1 >= 48, F1 =< 57, F2 >= 48, F2 =< 57,
    number_codes(Whole, WholeCodes),
    Mag is Whole * 100 + (F1 - 48) * 10 + (F2 - 48),
    ( Neg == true -> Cents is -Mag ; Cents = Mag ).

collect_countries(I, Tbl, J, Acc0, Acc) :-
    ( J > I -> Acc = Acc0
    ;   arg(J, Tbl, Chain),
        append(Chain, Acc0, Acc1),
        J1 is J + 1,
        collect_countries(I, Tbl, J1, Acc1, Acc)
    ).

fmt_cents(C, Str) :-
    ( C < 0 -> Sign = "-", A is -C ; Sign = "", A = C ),
    W is A // 100, F is A mod 100,
    number_string(W, WS),
    ( F < 10 -> format(atom(FS), '0~d', [F]) ; number_string(F, FS) ),
    atom_concat(Sign, WS, T0),
    atom_concat(T0, '.', T1),
    atom_concat(T1, FS, Str).

emit_line(Out, Key, Acc) :-
    arg(1, Acc, Cnt), arg(2, Acc, IdSum), arg(3, Acc, AmtSum),
    arg(4, Acc, Mn), arg(5, Acc, Mx), arg(6, Acc, Nd), arg(7, Acc, NB),
    arg(8, Acc, NT),
    fmt_cents(AmtSum, AS), fmt_cents(Mn, MS), fmt_cents(Mx, XS),
    format(string(Line), '~w ~d ~d ~w ~w ~w ~d ~d ~d~n',
           [Key, Cnt, IdSum, AS, MS, XS, Nd, NB, NT]),
    format(Out, '~w', [Line]).
