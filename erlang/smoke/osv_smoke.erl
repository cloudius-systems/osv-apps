%% Copyright (C) 2026 Greg Burd
%%
%% This work is open source software, licensed under the terms of the
%% BSD license as described in the LICENSE file in the top-level directory.
%%
%% A short check that the Erlang runtime works on OSv.  Each step prints one
%% line; the last line is "OSV_SMOKE PASS" only if every step succeeded, and
%% the exit status is non-zero otherwise.
-module(osv_smoke).
-export([run/0]).

run() ->
    Steps = [{release, fun release/0},
             {forker, fun forker/0},
             {spawn, fun spawn_many/0},
             {ets, fun ets/0},
             {file, fun file_io/0},
             {tcp, fun tcp/0},
             {crypto, fun crypto/0},
             {compile, fun compile/0}],
    Results = [step(Name, F) || {Name, F} <- Steps],
    case lists:all(fun(R) -> R end, Results) of
        true -> io:format("OSV_SMOKE PASS~n"), halt(0);
        false -> io:format("OSV_SMOKE FAIL~n"), halt(1)
    end.

step(Name, F) ->
    try F() of
        Info -> io:format("OSV_SMOKE ~s ok ~0p~n", [Name, Info]), true
    catch
        C:R -> io:format("OSV_SMOKE ~s FAILED ~0p:~0p~n", [Name, C, R]), false
    end.

release() ->
    {erlang:system_info(otp_release), erlang:system_info(version),
     erlang:system_info(emu_flavor)}.

%% The runtime starts erl_child_setup with fork() and execve() at boot and
%% talks to it through the "forker" port.
forker() ->
    Names = [element(2, erlang:port_info(P, name)) || P <- erlang:ports()],
    true = lists:member("forker", Names),
    Names.

spawn_many() ->
    Self = self(),
    N = 10000,
    [spawn(fun() -> Self ! {done, I} end) || I <- lists:seq(1, N)],
    Want = N * (N + 1) div 2,
    Want = lists:sum([receive {done, I} -> I end || _ <- lists:seq(1, N)]),
    {spawned, N}.

ets() ->
    T = ets:new(osv_smoke, [set, public]),
    true = ets:insert(T, [{I, I * I} || I <- lists:seq(1, 1000)]),
    [{500, 250000}] = ets:lookup(T, 500),
    {size, ets:info(T, size)}.

file_io() ->
    File = "/tmp/osv_smoke.txt",
    Data = crypto:strong_rand_bytes(100000),
    ok = file:write_file(File, Data),
    {ok, Data} = file:read_file(File),
    ok = file:delete(File),
    {bytes, byte_size(Data)}.

tcp() ->
    {ok, L} = gen_tcp:listen(0, [binary, {active, false}, {ip, {127, 0, 0, 1}}]),
    {ok, Port} = inet:port(L),
    {ok, C} = gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}]),
    {ok, S} = gen_tcp:accept(L, 5000),
    ok = gen_tcp:send(C, <<"ping">>),
    {ok, <<"ping">>} = gen_tcp:recv(S, 4, 5000),
    [gen_tcp:close(X) || X <- [C, S, L]],
    {loopback, Port}.

crypto() ->
    <<"5148D04A", _/binary>> = binary:encode_hex(crypto:hash(sha256, <<"osv">>)),
    Key = crypto:strong_rand_bytes(32),
    IV = crypto:strong_rand_bytes(12),
    {C, Tag} = crypto:crypto_one_time_aead(aes_256_gcm, Key, IV, <<"plain">>, <<>>, true),
    <<"plain">> = crypto:crypto_one_time_aead(aes_256_gcm, Key, IV, C, <<>>, Tag, false),
    {openssl, element(3, hd(crypto:info_lib()))}.

compile() ->
    Forms = [{attribute, 1, module, osv_smoke_gen},
             {attribute, 2, export, [{f, 1}]},
             {function, 3, f, 1, [{clause, 3, [{var, 3, 'X'}], [],
                                   [{op, 3, '*', {var, 3, 'X'}, {integer, 3, 2}}]}]}],
    {ok, Mod, Bin} = compile:forms(Forms),
    {module, Mod} = code:load_binary(Mod, "osv_smoke_gen.erl", Bin),
    42 = Mod:f(21),
    {compiled, Mod}.
