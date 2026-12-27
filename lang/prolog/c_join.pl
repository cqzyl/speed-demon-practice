% Speed Demon II practice — Track C (Join) in ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/c_join.pl -g main -t halt -- <data_dir> <out_dir>
%
% Reads <data_dir>/regions.csv and records.csv in octet mode and writes
% aggregates.txt byte-for-byte equivalent to track-c/c_join.py. Octet strings
% make string_length/2 the UTF-8 byte count and string order the UTF-8 byte
% order. CSV records are matched in C by a compiled PCRE2 pattern
% (library(pcre), shipped in Ubuntu's swi-prolog-nox), avoiding a 20M-step
% Prolog per-byte scanner on the 19.8 MB sample.

:- use_module(library(assoc)).
:- use_module(library(pcre)).

main :-
    catch(main_body, E, (print_message(error, E), halt(1))).

get_time_stamp(T) :- get_time(T).

main_body :-
    get_time_stamp(T0),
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
    re_compile(Pat, Re, [capture_type(range), utf(true), anchored(true), optimise(true)]),
    skip_bom(Buf, Len, 1, AfterBom),
    skip_header(Buf, Len, AfterBom, Start),
    TblSize = 65536,
    functor(CtryTbl, ctry, TblSize),
    init_nil(TblSize, CtryTbl),
    SeenSize = 1048576,
    functor(SeenTbl, seen, SeenSize),
    init_nil(SeenSize, SeenTbl),
    nb_setval(pc_rec, Start),
    ( catch(process_records(Buf, Len, Re, Regions, CtryTbl, SeenTbl, SeenSize,
                            Start), E,
            ( nb_getval(pc_rec, RE),
              format(user_error, 'STAGE_PC EXC rec_at=~w ~w~n', [RE, E]),
              halt(2) ))
    ->  true
    ;   nb_getval(pc_rec, RF),
        format(user_error, 'STAGE_PC FAIL rec_at=~w~n', [RF]),
        halt(3)
    ),
    get_time_stamp(T1), D1 is T1 - T0,
    format(user_error, 'STAGE_PC processed in ~2f s~n', [D1]),
    collect_countries(TblSize, CtryTbl, 1, [], Pairs0),
    keysort(Pairs0, Pairs),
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

process_records(Buf, Len, Re, Regions, CtryTbl, SeenTbl, SeenSize, I0) :-
    ( I0 > Len -> true
    ; nb_setval(pc_rec, I0),
      skip_bom(Buf, Len, I0, I1),
      From0 is I1 - 1,
      ( re_matchsub(Re, Buf, Sub, [start(From0)]) -> true
      ; sub_string(Buf, From0, 80, _, Peek),
        format(user_error, 'STAGE_PC NOMATCH from0=~w peek=~w~n', [From0, Peek]),
        fail
      ),
      ( From0 =:= 34 -> format(user_error, 'STAGE_PC first_sub=~w~n', [Sub]) ; true ),
      get_dict(0, Sub, M0-MatchLen),
      ( M0 =:= From0, MatchLen > 0 -> true
      ; format(user_error, 'STAGE_PC BADMATCH from0=~w got=~w-~w~n',
               [From0, M0, MatchLen]),
        fail
      ),
      NextI is I1 + MatchLen,
      dict_range(1, Sub, Q1S-Q1L), dict_range(2, Sub, U1S-U1L),
      dict_range(3, Sub, Q2S-Q2L), dict_range(4, Sub, U2S-U2L),
      dict_range(5, Sub, Q3S-Q3L), dict_range(6, Sub, U3S-U3L),
      dict_range(7, Sub, Q4S-Q4L), dict_range(8, Sub, U4S-U4L),
      dict_range(9, Sub, Q5S-Q5L), dict_range(10, Sub, U5S-U5L),
      field_value(Buf, Q1S-Q1L, U1S-U1L, IdS),
      field_value(Buf, Q2S-Q2L, U2S-U2L, NameS),
      field_value(Buf, Q3S-Q3L, U3S-U3L, NoteS),
      field_value(Buf, Q4S-Q4L, U4S-U4L, RidS),
      field_value(Buf, Q5S-Q5L, U5S-U5L, AmtS),
      number_string(Id, IdS),
      number_string(Rid, RidS),
      parse_cents(AmtS, Cents),
      ( get_assoc(Rid, Regions, Country) -> true ; Country = "_UNMATCHED" ),
      term_hash(Country, CH),
      CIdx is (CH mod 65536) + 1,
      arg(CIdx, CtryTbl, CChain),
      ( lookup_acc(CChain, Country, Acc) -> true
      ; new_acc(Acc),
        nb_setarg(CIdx, CtryTbl, [Country-Acc|CChain])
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
      process_records(Buf, Len, Re, Regions, CtryTbl, SeenTbl, SeenSize, NextI)
    ).

dict_range(Key, Dict, Range) :-
    ( get_dict(Key, Dict, Range) -> true ; Range = 0-0 ).

lookup_acc([Key-Acc|_], Key, Acc) :- !.
lookup_acc([_|T], Key, Acc) :- lookup_acc(T, Key, Acc).

% A matched quoted group has Start > 0; an unmatched range is 0-0.
field_value(Buf, QS-QL, US-UL, Field) :-
    ( QS > 0 ->
        sub_string(Buf, QS, QL, _, Raw),
        ( sub_string(Raw, _, _, _, "\"") ->
            split_string(Raw, "\"", "", Parts),
            atomics_to_string(Parts, "\"", Field)
        ;   Field = Raw
        )
    ;   sub_string(Buf, US, UL, _, Field)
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
    format(Out, '~w ~d ~d ~w ~w ~w ~d ~d ~d~n',
           [Key, Cnt, IdSum, AS, MS, XS, Nd, NB, NT]).
