% Speed Demon II practice — Track C (Join) in ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/c_join.pl -g main -t halt -- <data_dir> <out_dir>
%
% Reads <data_dir>/regions.csv and records.csv in octet mode and writes
% aggregates.txt byte-for-byte equivalent to track-c/c_join.py. Octet strings
% make string_length/2 the UTF-8 byte count and string order the UTF-8 byte
% order. CSV records are matched in C by re_foldl/6 over a compiled PCRE2
% pattern (library(pcre), shipped in Ubuntu's swi-prolog-nox), avoiding both a
% 20M-step Prolog per-byte scanner and per-record subject conversion of the
% 19.8 MB buffer.

:- use_module(library(assoc)).
:- use_module(library(pcre)).

main :-
    catch(main_body, E, (print_message(error, E), halt(1))).

get_time_stamp(T) :- get_time(T).

main_body :-
    get_time_stamp(T0),
    nb_setval(pc_t0, T0),
    current_prolog_flag(argv, [DataDir, OutDir]),
    !,
    atom_concat(DataDir, '/regions.csv', RegionsPath),
    atom_concat(DataDir, '/records.csv', RecordsPath),
    atom_concat(OutDir, '/aggregates.txt', OutPath),
    load_regions(RegionsPath, Regions),
    assoc_to_list(Regions, RegionPairs),
    length(RegionPairs, NR),
    format(user_error, 'STAGE_PC regions=~w~n', [NR]),
    read_file_to_string(RecordsPath, Buf, [encoding(octet)]),
    string_length(Buf, Len),
    format(user_error, 'STAGE_PC buf=~w~n', [Len]),
    record_pattern(Pat),
    % Default capture_type(string) is essential: capture_type(range) makes
    % pcre4pl convert UTF-8 byte offsets to character offsets for all 11
    % capture groups per record, rescanning from the buffer start (quadratic
    % on the 19.8 MB sample).
    re_compile(Pat, Re, [capture_type(string), utf(true), optimise(true)]),
    skip_bom(Buf, Len, 1, AfterBom),
    skip_header(Buf, Len, AfterBom, Start),
    From0 is Start - 1,
    TblSize = 65536,
    functor(CtryTbl, ctry, TblSize),
    init_nil(TblSize, CtryTbl),
    SeenSize = 1048576,
    functor(SeenTbl, seen, SeenSize),
    init_nil(SeenSize, SeenTbl),
    ( catch(re_foldl(consume(Buf, Regions, CtryTbl, SeenTbl, SeenSize),
                     Re, Buf, 0, NRec, [start(From0)]),
            E,
            ( format(user_error, 'STAGE_PC EXC at_record=~w ~w~n', [NRec, E]),
              halt(2) ))
    ->  true
    ;   format(user_error, 'STAGE_PC FOLD_FAIL at_record=~w~n', [NRec]),
        halt(3)
    ),
    get_time_stamp(T1), D1 is T1 - T0,
    format(user_error, 'STAGE_PC records=~w processed in ~2f s~n', [NRec, D1]),
    collect_countries(TblSize, CtryTbl, 1, [], Pairs0),
    keysort(Pairs0, Pairs),
    nb_setval(pc_line, 0),
    setup_call_cleanup(
        open(OutPath, write, Out, [encoding(octet)]),
        forall(member(Key-Acc, Pairs), emit_line(Out, Key, Acc)),
        close(Out)
    ),
    get_time_stamp(T2), D2 is T2 - T0,
    format(user_error, 'STAGE_PC done in ~2f s~n', [D2]).

% Five CSV fields; quoted branch captures inner content ("" escapes a quote
% and bare LF/CR are allowed), unquoted branch stops at comma or CR/LF.
record_pattern(Pat) :-
    Field = "(?:\"((?:[^\"]+|\"\")*)\"|([^,\r\n]*))",
    atomics_to_string([Field, ",", Field, ",", Field, ",", Field, ",", Field,
                       "(?:\\r\\n|\\n|\\r|\\z)"], "", Pat).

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

skip_bom(S, Len, I0, I) :-
    I1 is I0 + 1,
    I2 is I0 + 2,
    I2 =< Len,
    string_code(I0, S, 239),
    string_code(I1, S, 187),
    string_code(I2, S, 191),
    !,
    I is I0 + 3.
skip_bom(_, _, I, I).

skip_header(S, Len, I, Out) :-
    ( I > Len ->
        Out is Len + 1
    ;   string_code(I, S, C),
        ( C =:= 10 ->
            Out is I + 1
        ;   I1 is I + 1,
            ( C =:= 13, I1 =< Len, string_code(I1, S, 10) ->
                Out is I1 + 1
            ;   skip_header(S, Len, I1, Out)
            )
        )
    ).

consume(_Buf, Regions, CtryTbl, SeenTbl, SeenSize, Sub, N0, N) :-
    dict_str(1, Sub, Q1), dict_str(2, Sub, U1),
    dict_str(3, Sub, Q2), dict_str(4, Sub, U2),
    dict_str(5, Sub, Q3), dict_str(6, Sub, U3),
    dict_str(7, Sub, Q4), dict_str(8, Sub, U4),
    dict_str(9, Sub, Q5), dict_str(10, Sub, U5),
    field_str(Q1, U1, IdRaw),
    strip_bom_field(IdRaw, IdS),
    field_str(Q2, U2, NameS),
    field_str(Q3, U3, NoteS),
    field_str(Q4, U4, RidS),
    field_str(Q5, U5, AmtS),
    number_string(Id, IdS),
    number_string(Rid, RidS),
    parse_cents(AmtS, Cents),
    ( ( string_code(1, IdRaw, C1), C1 > 127 )
    -> format(user_error, 'STAGE_PC rawbom=~w idraw=~w id=~w rid=~w cents=~w~n',
              [N0, IdRaw, Id, Rid, Cents])
    ;  true
    ),
    ( memberchk(Id, [30, 585, 813, 878, 1033, 1168])
    -> format(user_error, 'STAGE_PC bomid=~w idraw=~w rid=~w cents=~w~n',
              [N0, IdRaw, Rid, Cents])
    ;  true
    ),
    ( get_assoc(Rid, Regions, Country) -> true ; Country = "_UNMATCHED" ),
    term_hash(Country, CH),
    CIdx is (CH mod 65536) + 1,
    arg(CIdx, CtryTbl, CChain),
    ( lookup_acc(CChain, Country, Acc) -> true
    ; new_acc(Acc0),
      % nb_setarg/3 copies the inserted value, so mutate the stored copy,
      % not the local Acc0 (which would silently lose the first record).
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
    arg(8, Acc, NT0), NT is NT0 + NTL, nb_setarg(8, Acc, NT),
    N is N0 + 1,
    ( N mod 25000 =:= 0
    -> nb_getval(pc_t0, T0), get_time(T), Elapsed is T - T0,
       format(user_error, 'STAGE_PC progress=~w elapsed=~2f~n', [N, Elapsed])
    ;  true
    ).

dict_str(Key, Dict, Str) :-
    ( get_dict(Key, Dict, Str) -> true ; Str = "" ).

lookup_acc([Key-Acc|_], Key, Acc) :- !.
lookup_acc([_|T], Key, Acc) :- lookup_acc(T, Key, Acc).

% A matched non-empty quoted group holds the inner text (with "" escapes);
% unmatched groups hold "". An empty quoted field "" and an empty unquoted
% field both produce "".
field_str(Q, U, Field) :-
    ( Q == "" -> Field = U
    ; unescape_dq(Q, Field)
    ).

unescape_dq(Q, Field) :-
    string_codes(Q, Codes),
    unescape_codes(Codes, Out),
    string_codes(Field, Out).

unescape_codes([], []).
unescape_codes([34, 34|T], [34|R]) :- !, unescape_codes(T, R).
unescape_codes([C|T], [C|R]) :- unescape_codes(T, R).

strip_bom_field(S, Out) :-
    ( string_code(1, S, 239), string_code(2, S, 187), string_code(3, S, 191)
    -> sub_string(S, 3, _, _, Out)
    ;   Out = S
    ).

% Parse -?[0-9]+\.[0-9]{2} into exact integer cents; cut discards append/3
% choicepoints so the main aggregation loop stays fully deterministic.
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
    nb_getval(pc_line, L0), L is L0 + 1, nb_setval(pc_line, L),
    ( L =< 3 -> format(user_error, 'STAGE_PC out~w=~w~n', [L, Line]) ; true ),
    format(Out, '~w', [Line]).
