%% Copyright (C) 2026 Greg Burd
%%
%% This work is open source software, licensed under the terms of the
%% BSD license as described in the LICENSE file in the top-level directory.
%%
%% An epmd module (kernel's -epmd_module) for running the test node as a
%% distributed node without an epmd daemon.  Registering always succeeds and
%% looking up another node always answers noport, so the node is alive (what
%% Common Test's node helpers check first) but cannot reach other nodes.
-module(osv_no_epmd).
-export([start_link/0, register_node/2, register_node/3, port_please/2,
         port_please/3, names/0, names/1, address_please/3,
         listen_port_please/2]).

start_link() -> ignore.

register_node(Name, Port) -> register_node(Name, Port, inet_tcp).

register_node(_Name, _Port, _Family) -> {ok, 1 + rand:uniform(16#fffffff0)}.

port_please(Name, Host) -> port_please(Name, Host, infinity).

port_please(_Name, _Host, _Timeout) -> noport.

names() -> names(localhost).

names(_Host) -> {error, address}.

address_please(_Name, Host, Family) -> inet:getaddr(Host, Family).

listen_port_please(_Name, _Host) -> {ok, 0}.
