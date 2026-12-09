%% Copyright (C) 2026 Greg Burd
%%
%% This work is open source software, licensed under the terms of the
%% BSD license as described in the LICENSE file in the top-level directory.
%%
%% Runs one OTP application's released test suites with Common Test, the way
%% ts:run/2 does, but inside the emulator it was started in (no extra node is
%% spawned), and so that the run can be resumed after the system stops.
%%
%%   erl ... -s osv_ct_run main App TestRoot StateDir ConsolePath
%%   erl ... -s osv_ct_run project Name SuiteDir LogDir StateDir ConsolePath [EunitMod ...]
%%
%% The second form runs another project's Common Test suites (every *_SUITE
%% module in SuiteDir, logs in LogDir) and then its eunit modules, with the
%% same records and resume rule; the lfe app uses it.
%%
%% App is e.g. stdlib (TestRoot/stdlib_test/stdlib.spec is the test spec).  The
%% state file StateDir/App.state, written by osv_ct_hook, survives a reboot.  On
%% start the runner reads it: suites recorded as done are not run again; if the
%% last record is a test case start with no end, that case stopped the system
%% and is skipped by name from now on; if the last record is a suite start or
%% a case end of an unfinished suite, the suite stopped the system outside a
%% test case and is not run again.  Everything else in the application's spec
%% (skipped groups and cases) is kept.
-module(osv_ct_run).
-export([main/1, project/1]).

main([AppA, RootA, StateDirA, ConA]) ->
    App = atom_to_list(AppA),
    Root = atom_to_list(RootA),
    Con = atom_to_list(ConA),
    TS = filename:join(Root, "test_server"),
    StateFile = filename:join(atom_to_list(StateDirA), App ++ ".state"),
    ok = filelib:ensure_dir(StateFile),
    {ok, C} = file:open(Con, [append, raw, binary]),
    Say = fun(Fmt, Args) -> file:write(C, ["OSVCT ", io_lib:format(Fmt, Args), "\n"]) end,
    {Done, Cases, Whole, Boot} = resume(StateFile, Say),
    Say("APP_START ~s boot ~p otp ~s erts ~s", [App, Boot, erlang:system_info(otp_release),
                                              erlang:system_info(version)]),
    ok = file:set_cwd(TS),
    Spec0 = consult_spec(filename:join([Root, App ++ "_test", App ++ ".spec"])),
    Dir = "../" ++ App ++ "_test",
    All = all_suites(filename:join(Root, App ++ "_test")),
    Remaining = [S || S <- All, not lists:member(S, Done), not lists:member(S, Whole)],
    Say("APP_PLAN ~s suites ~p done ~p crashed_whole ~p crashed_cases ~0p",
        [App, length(All), length(Done), Whole, Cases]),
    case Remaining of
        [] ->
            Say("APP_DONE ~s nothing_left", [App]);
        _ ->
            %% The application's own spec terms, for the suites still to run
            %% only: a skip_groups term names its suite, and Common Test runs
            %% a suite named in any term.
            Spec = [{suites, Dir, Remaining} |
                    [T || T <- Spec0, not is_suites_all(T), keep_term(T, Remaining)]] ++
                [{skip_cases, Dir, S, Cs, "stopped the system in an earlier boot"}
                 || {S, Cs} <- Cases, lists:member(S, Remaining)],
            SpecFile = filename:join(TS, "osv-" ++ App ++ "-" ++ integer_to_list(Boot) ++ ".spec"),
            ok = file:write_file(SpecFile, [io_lib:format("~0p.~n", [T]) || T <- Spec]),
            R = ct:run_test([{spec, [SpecFile]}, {allow_user_terms, true}, {logdir, TS},
                             {config, [filename:join(TS, "ts.config"),
                                       filename:join(TS, "ts.unix.config")]},
                             {scale_timetraps, true}, {abort_if_missing_suites, true},
                             {ct_hooks, [{osv_ct_hook, [{console, Con}, {state, StateFile}]}]}]),
            Say("CT_RESULT ~s ~0p", [App, R]),
            Say("APP_DONE ~s ran ~p", [App, length(Remaining)])
    end,
    file:close(C),
    erlang:halt(0, [{flush, true}]).

project([NameA, DirA, LogA, StateDirA, ConA | Eunit]) ->
    Name = atom_to_list(NameA),
    Dir = atom_to_list(DirA),
    Log = atom_to_list(LogA),
    Con = atom_to_list(ConA),
    StateFile = filename:join(atom_to_list(StateDirA), Name ++ ".state"),
    ok = filelib:ensure_dir(StateFile),
    ok = filelib:ensure_dir(filename:join(Log, "x")),
    {ok, C} = file:open(Con, [append, raw, binary]),
    Say = fun(Fmt, Args) -> file:write(C, ["OSVCT ", io_lib:format(Fmt, Args), "\n"]) end,
    {Done, Cases, Whole, Boot} = resume(StateFile, Say),
    Say("APP_START ~s boot ~p otp ~s", [Name, Boot, erlang:system_info(otp_release)]),
    All = lists:sort([list_to_atom(filename:basename(F, ".beam"))
                      || F <- filelib:wildcard(filename:join(Dir, "*_SUITE.beam"))]),
    Remaining = [S || S <- All, not lists:member(S, Done), not lists:member(S, Whole)],
    Say("APP_PLAN ~s suites ~p done ~p crashed_whole ~p crashed_cases ~0p",
        [Name, length(All), length(Done), Whole, Cases]),
    case Remaining of
        [] -> ok;
        _ ->
            Spec = [{suites, Dir, Remaining}] ++
                [{skip_cases, Dir, S, Cs, "stopped the system in an earlier boot"}
                 || {S, Cs} <- Cases, lists:member(S, Remaining)],
            SpecFile = filename:join(Log, "osv-" ++ integer_to_list(Boot) ++ ".spec"),
            ok = file:write_file(SpecFile, [io_lib:format("~0p.~n", [T]) || T <- Spec]),
            R = ct:run_test([{spec, [SpecFile]}, {logdir, Log}, {auto_compile, false},
                             {ct_hooks, [{osv_ct_hook, [{console, Con}, {state, StateFile}]}]}]),
            Say("CT_RESULT ~s ~0p", [Name, R])
    end,
    % An eunit module is one unit for resume: "S" before it runs and "D"
    % after, in the state file the hook writes, so a module that stopped the
    % system is recorded as stopped whole and not run again.
    {ok, SF} = file:open(StateFile, [append, binary]),
    Mark = fun(Tag, M) -> ok = file:write(SF, [Tag, " ", atom_to_list(M), "\n"]),
                          ok = file:datasync(SF) end,
    [Say("EUNIT_SKIP ~s stopped the system in an earlier boot", [M])
     || M <- Eunit, lists:member(M, Whole)],
    [begin
         Mark("S", M),
         Say("EUNIT_START ~s", [M]),
         ER = try eunit:test(M, [verbose]) catch Cl:E -> {Cl, E} end,
         Say("EUNIT_RESULT ~s ~0p", [M, ER]),
         Mark("D", M)
     end || M <- Eunit, not lists:member(M, Done), not lists:member(M, Whole)],
    ok = file:close(SF),
    Say("APP_DONE ~s", [Name]),
    file:close(C),
    erlang:halt(0, [{flush, true}]).

%% Read the state file, record what the last boot left unfinished, start a new
%% boot record, and return {DoneSuites, [{Suite, [Case]}], WholeSuites, Boot}.
%% Only the very last line decides: a boot that stopped before its first event
%% leaves "B n" last, so nothing is charged to a test case twice.
resume(File, Say) ->
    Lines = case file:read_file(File) of
                {ok, B} -> [string:split(L, " ", all)
                            || L <- string:split(binary_to_list(B), "\n", all), L =/= ""];
                {error, enoent} -> []
            end,
    Done = lists:usort([list_to_atom(S) || ["D", S] <- Lines]),
    New = case lists:reverse(Lines) of
              [["T", S, TC] | _] -> unfinished(S, Done, ["C", S, TC], Say);
              [["E", S, _] | _] -> unfinished(S, Done, ["X", S], Say);
              [["S", S] | _] -> unfinished(S, Done, ["X", S], Say);
              _ -> []
          end,
    Boot = length([x || ["B" | _] <- Lines]) + 1,
    ok = file:write_file(File, [[lists:join(" ", R), "\n"] || R <- New] ++
                             ["B ", integer_to_list(Boot), "\n"], [append]),
    All = Lines ++ New,
    Cases0 = [{list_to_atom(S), list_to_atom(TC)} || ["C", S, TC] <- All],
    Suites = lists:usort([S || {S, _} <- Cases0]),
    Cases = [{S, lists:usort([TC || {S1, TC} <- Cases0, S1 =:= S])} || S <- Suites],
    Whole = lists:usort([list_to_atom(S) || ["X", S] <- All]),
    {Done, Cases, Whole, Boot}.

unfinished(S, Done, Rec, Say) ->
    case lists:member(list_to_atom(S), Done) of
        true -> [];
        false ->
            Say("RESUME_RECORD ~s", [lists:join(" ", Rec)]),
            [Rec]
    end.

consult_spec(File) ->
    {ok, Terms} = file:consult(File),
    Terms.

is_suites_all({suites, _, all}) -> true;
is_suites_all(_) -> false.

%% Keep a spec term unless it names a suite that is not to run.
keep_term(T, Remaining) when is_tuple(T), tuple_size(T) >= 3 ->
    case element(1, T) of
        K when K =:= skip_groups; K =:= skip_cases; K =:= groups; K =:= cases;
               K =:= skip_suites ->
            S = element(3, T),
            not is_atom(S) orelse lists:member(S, Remaining);
        _ -> true
    end;
keep_term(_, _) -> true.

all_suites(Dir) ->
    lists:sort([list_to_atom(filename:basename(F, ".erl"))
                || F <- filelib:wildcard(filename:join(Dir, "*_SUITE.erl"))]).
