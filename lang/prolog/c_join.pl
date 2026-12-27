% Speed Demon II practice — Track C (Join) in ISO SWI-Prolog.
%
%   swipl -q -f lang/prolog/c_join.pl -g main -t halt -- <data_dir> <out_dir>
%
% Reads <data_dir>/regions.csv and records.csv in octet mode and writes
% aggregates.txt byte-for-byte equivalent to track-c/c_join.py. Octet strings
% make length() the UTF-8 byte count and string order the UTF-8 byte order.

:- use_module(library(assoc)).

main :-
    catch(main_body, E, (print_message(error, E), halt(1))).

main_body :-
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
    skip_bom(Buf, Len, 1, AfterBom),
    skip_header(Buf, Len, AfterBom, Start),
    empty_assoc(Empty),
    TblSize = 1048576,
    functor(SeenTbl, seen, TblSize),
    init_nil(TblSize, SeenTbl),
    nb_setval(pc_rec, Start),
    ( catch(process_records(Buf, Len, Start, Regions, Empty, SeenTbl, Empty,
                            Aggs, NBytes), E,
            ( nb_getval(pc_rec, RE),
              format(user_error, 'STAGE_PC EXC rec_at=~w ~w~n', [RE, E]),
              halt(2) ))
    ->  true
    ;   nb_getval(pc_rec, RF),
        format(user_error, 'STAGE_PC FAIL rec_at=~w~n', [RF]),
        halt(3)
    ),
    format(user_error, 'STAGE_PC processed~n', []),
    assoc_to_list(Aggs, Pairs),
    setup_call_cleanup(
        open(OutPath, write, Out, [encoding(octet)]),
        forall(member(Key-Acc, Pairs), emit_line(Out, Key, Acc, NBytes)),
        close(Out)
    ).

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
    Acc = agg(0, 0, 0, 0, 0, 0, 0),
    nb_setarg(1, Acc, 0), nb_setarg(2, Acc, 0), nb_setarg(3, Acc, 0),
    nb_setarg(4, Acc, 0), nb_setarg(5, Acc, 0),
    nb_setarg(6, Acc, 0), nb_setarg(7, Acc, 0).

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

process_records(S, Len, I0, Regions, A0, SeenTbl, NB0, A, NB) :-
    ( I0 > Len -> A = A0, NB = NB0
    ; nb_setval(pc_rec, I0),
      skip_bom(S, Len, I0, I1),
      scan_record(S, Len, I1, 0, [], [], Fields, I2),
      Fields = [IdS, NameS, NoteS, RidS, AmtS],
      number_string(Id, IdS),
      number_string(Rid, RidS),
      parse_cents(AmtS, Cents),
      ( get_assoc(Rid, Regions, Country) -> true ; Country = "_UNMATCHED" ),
      ( get_assoc(Country, A0, Acc) -> A1 = A0
      ; new_acc(Acc), put_assoc(Country, A0, Acc, A1)
      ),
      arg(1, Acc, Cnt0), Cnt is Cnt0 + 1, nb_setarg(1, Acc, Cnt),
      arg(2, Acc, Sum0), Sum is Sum0 + Id, nb_setarg(2, Acc, Sum),
      arg(3, Acc, Amt0), Amt is Amt0 + Cents, nb_setarg(3, Acc, Amt),
      arg(4, Acc, Mn0), ( Cnt =:= 1 -> Mn = Cents ; Mn is min(Mn0, Cents) ),
      nb_setarg(4, Acc, Mn),
      arg(5, Acc, Mx0), ( Cnt =:= 1 -> Mx = Cents ; Mx is max(Mx0, Cents) ),
      nb_setarg(5, Acc, Mx),
      term_hash(Country-NameS, H),
      BIdx is (H mod 1048576) + 1,
      arg(BIdx, SeenTbl, Chain),
      ( memberchk(Country-NameS, Chain) -> true
      ; nb_setarg(BIdx, SeenTbl, [Country-NameS|Chain]),
        arg(6, Acc, Nd0), Nd is Nd0 + 1, nb_setarg(6, Acc, Nd)
      ),
      string_length(NameS, NL),
      string_length(NoteS, NTL),
      arg(7, Acc, NBc0), NBc is NBc0 + NL, nb_setarg(7, Acc, NBc),
      ( get_assoc(Country, NB0, NTOld) -> NTNew is NTOld + NTL ; NTNew = NTL ),
      put_assoc(Country, NB0, NTNew, NB1),
      process_records(S, Len, I2, Regions, A1, SeenTbl, NB1, A, NB)
    ).

% Parse -?[0-9]+\.[0-9]{2} into exact integer cents.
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

% scan_record(+S, +Len, +I, +Mode, +CurRev, +FieldsRev, -Fields, -NextI)
% Modes: 0 = field start, 1 = inside quotes, 2 = unquoted, 3 = after quote.
scan_record(S, Len, I, Mode, Cur, FRev, Fields, NextI) :-
    ( I > Len ->
        ( Mode =:= 1 -> throw(error(csv_parse(unclosed_quote), _))
        ; finish_at_eof(Cur, FRev, Fields), NextI is Len + 1 )
    ;   string_code(I, S, C),
        (   ( C =:= 10 ; C =:= 13 ),
            ( Mode =:= 0 ; Mode =:= 2 ; Mode =:= 3 )
        ->  push_field(Cur, FRev, FRev1),
            reverse(FRev1, Fields),
            I1 is I + 1,
            ( C =:= 13, I1 =< Len, string_code(I1, S, 10)
            ->  NextI is I1 + 1
            ;   NextI = I1
            )
        ;   step(Mode, C, I, S, Cur, FRev, Mode1, Cur1, FRev1),
            I1 is I + 1,
            scan_record(S, Len, I1, Mode1, Cur1, FRev1, Fields, NextI)
        )
    ).

finish_at_eof(Cur, FRev, Fields) :-
    push_field(Cur, FRev, FRev1),
    reverse(FRev1, Fields).

push_field(Cur, FRev, [Field|FRev]) :-
    reverse(Cur, FieldCodes),
    string_codes(Field, FieldCodes).

step(0, 34, _, _, Cur, FRev, 1, Cur, FRev) :- !.
step(0, 44, _, _, Cur, FRev, 0, [], [Field|FRev]) :-
    !, reverse(Cur, Codes), string_codes(Field, Codes).
step(0, C, _, _, _, FRev, 2, [C], FRev) :- !.

step(2, 44, _, _, Cur, FRev, 0, [], [Field|FRev]) :-
    !, reverse(Cur, Codes), string_codes(Field, Codes).
step(2, C, _, _, Cur, FRev, 2, [C|Cur], FRev) :- !.

step(1, 34, _, _, Cur, FRev, 3, Cur, FRev) :- !.
step(1, C, _, _, Cur, FRev, 1, [C|Cur], FRev) :- !.

step(3, 34, _, _, Cur, FRev, 1, [34|Cur], FRev) :- !.
step(3, 44, _, _, Cur, FRev, 0, [], [Field|FRev]) :-
    !, reverse(Cur, Codes), string_codes(Field, Codes).
step(3, Bad, _, _, _, _, _, _, _) :-
    throw(error(csv_parse(bad_after_quote(Bad)), _)).

fmt_cents(C, Str) :-
    ( C < 0 -> Sign = "-", A is -C ; Sign = "", A = C ),
    W is A // 100, F is A mod 100,
    number_string(W, WS),
    ( F < 10 -> format(atom(FS), '0~d', [F]) ; number_string(F, FS) ),
    atom_concat(Sign, WS, T0),
    atom_concat(T0, '.', T1),
    atom_concat(T1, FS, Str).

emit_line(Out, Key, Acc, NBytes) :-
    arg(1, Acc, Cnt), arg(2, Acc, IdSum), arg(3, Acc, AmtSum),
    arg(4, Acc, Mn), arg(5, Acc, Mx), arg(6, Acc, Nd), arg(7, Acc, NB),
    get_assoc(Key, NBytes, NT),
    fmt_cents(AmtSum, AS), fmt_cents(Mn, MS), fmt_cents(Mx, XS),
    format(Out, '~w ~d ~d ~w ~w ~w ~d ~d ~d~n',
           [Key, Cnt, IdSum, AS, MS, XS, Nd, NB, NT]).
