%% Copyright (C) 2026 Greg Burd
%%
%% This work is open source software, licensed under the terms of the
%% BSD license as described in the LICENSE file in the top-level directory.
%%
%% Common Test hook used by osv_ct_run.  It reports every suite and test case
%% event as one "OSVCT ..." line on a console file that stays valid even if a
%% port program replaces the emulator's standard output, and it appends a
%% short record of each event to a state file, synced, so that the runner can
%% tell after a reboot which suites are finished and which test case was
%% running when the system stopped.
-module(osv_ct_hook).

-export([id/1, init/2,
         pre_init_per_suite/3, post_end_per_suite/4,
         pre_init_per_testcase/4, post_end_per_testcase/5,
         on_tc_fail/4, on_tc_skip/4, terminate/1]).

-record(st, {con, state}).

id(_Opts) -> ?MODULE.

%% Opts: [{console, Path}, {state, Path}].  Not raw: Common Test calls the
%% hook from several processes, and a raw file belongs to the one that opened it.
init(_Id, Opts) ->
    {ok, Con} = file:open(proplists:get_value(console, Opts), [append, binary]),
    {ok, St} = file:open(proplists:get_value(state, Opts), [append, binary]),
    {ok, #st{con = Con, state = St}, 0}.

pre_init_per_suite(Suite, Config, S) ->
    record(S, ["S ", a(Suite)]),
    say(S, ["SUITE_START ", a(Suite)]),
    {Config, S}.

post_end_per_suite(Suite, _Config, Return, S) ->
    say(S, ["SUITE_END ", a(Suite)]),
    record(S, ["D ", a(Suite)]),
    {Return, S}.

pre_init_per_testcase(Suite, TC, Config, S) ->
    record(S, ["T ", a(Suite), " ", a(TC)]),
    say(S, ["TC_START ", a(Suite), " ", a(TC), " ", group(Config)]),
    {Config, S}.

post_end_per_testcase(Suite, TC, Config, Return, S) ->
    Status = proplists:get_value(tc_status, Config, unknown),
    say(S, ["TC_END ", a(Suite), " ", a(TC), " ", group(Config), " ", short(Status)]),
    record(S, ["E ", a(Suite), " ", a(TC)]),
    {Return, S}.

on_tc_fail(Suite, TC, Reason, S) ->
    say(S, ["FAIL ", a(Suite), " ", tc(TC), " ", short(Reason)]),
    S.

on_tc_skip(Suite, TC, Reason, S) ->
    say(S, ["SKIP ", a(Suite), " ", tc(TC), " ", short(Reason)]),
    S.

terminate(#st{con = Con, state = St}) ->
    _ = file:close(St),
    _ = file:close(Con),
    ok.

%% The console line: "OSVCT <text>\n", written in one call.
say(#st{con = Con}, Text) ->
    _ = file:write(Con, ["OSVCT ", Text, "\n"]),
    ok.

%% The state record: one line, synced before the event it announces runs.
record(#st{state = St}, Text) ->
    ok = file:write(St, [Text, "\n"]),
    ok = file:datasync(St).

a(X) when is_atom(X) -> atom_to_list(X);
a(X) -> lists:flatten(io_lib:format("~0p", [X])).

tc({TC, Group}) when is_atom(TC) -> [a(TC), " ", a(Group)];
tc(TC) -> [a(TC), " -"].

group(Config) ->
    case proplists:get_value(tc_group_properties, Config) of
        undefined -> "-";
        Props -> a(proplists:get_value(name, Props, '-'))
    end.

%% A reason or status on one line, at most 400 characters.
short(X) ->
    S0 = lists:flatten(io_lib:format("~0P", [X, 25])),
    S1 = [case C of $\n -> $\s; $\r -> $\s; _ -> C end || C <- S0],
    lists:sublist(S1, 400).
