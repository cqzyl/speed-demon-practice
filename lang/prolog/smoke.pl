% Speed Demon II practice — SWI-Prolog toolchain smoke (no foreign libraries).
:- initialization(main, main).

main :-
    current_prolog_flag(version, V),
    current_prolog_flag(argv, Args),
    ( Args = [File | _] ->
        read_first_line(File, Line),
        split_string(Line, " ", "", Fields),
        ( Fields = [_, _, Endpoint | _] -> true ; Endpoint = "<short>" ),
        format("swipl=~w fields=~w endpoint=~w~n", [V, Fields, Endpoint])
    ;   format("swipl=~w (no input file)~n", [V])
    ).

read_first_line(File, Line) :-
    setup_call_cleanup(
        open(File, read, Stream),
        read_line_to_string(Stream, Line),
        close(Stream)).
