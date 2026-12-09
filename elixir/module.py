#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
from osv.modules import api

erlang = api.require('erlang')

# What bin/elixir runs on Linux, without the shell script: erlexec with
# Elixir's library root and the elixir CLI.
ELIXIR = '-noshell -elixir_root /usr/lib/elixir/lib -pa /usr/lib/elixir/lib/elixir/ebin ' \
         '-s elixir start_cli'


def elixir(args):
    """Return the OSv command line that runs `elixir <args>`."""
    return '--env=LANG=C.UTF-8 ' + erlang.erl('%s -extra %s' % (ELIXIR, args))


# Print the Elixir and OTP versions.
default = api.run(elixir('-e "IO.puts(System.build_info()[:build])"'))
# An interactive Elixir shell (iex) on the console.
iex = api.run('--env=LANG=C.UTF-8 ' + erlang.erl(
    '-noshell -elixir_root /usr/lib/elixir/lib -pa /usr/lib/elixir/lib/elixir/ebin '
    '-user elixir -extra --no-halt +iex'))
# The smoke check test.sh runs: processes, a GenServer, a stream, a map, and
# compiling a module at run time.
smoke = api.run(elixir(
    '-e "5050 = Enum.sum(1..100); '
    '{:ok, a} = Agent.start_link(fn -> 0 end); '
    'Enum.each(1..1000, fn _ -> Agent.update(a, &(&1 + 1)) end); 1000 = Agent.get(a, & &1); '
    '[2, 4] = Stream.map([1, 2], &(&1 * 2)) |> Enum.to_list(); '
    '%{b: 2} = Map.put(%{}, :b, 2); '
    'defmodule M, do: def(f(x), do: x + 1); 2 = M.f(1); '
    'IO.puts(:elixir_smoke_ok)"'))

# Elixir's own test suites (lib/<app>/test), with tests/osv_ex_run.exs; needs
# `make tests` (see README.md).  The tests that start port programs, listed in
# tests/port-tests-<app>.txt, are set aside.
for _app in ['elixir', 'ex_unit', 'eex', 'logger']:
    _ports = '/elixir-tests/port-tests-%s.txt' % _app
    globals()['tests_' + _app] = api.run(
        '--env=LANG=C.UTF-8 ' + erlang.erl(
            '-noshell -elixir_root /elixir/lib -pa /elixir/lib/elixir/ebin -s elixir start_cli '
            '-extra -r /elixir-tests/osv_ex_run.exs -- %s /elixir /elixir-tests-state /dev/console%s'
            % (_app, ' ' + _ports if _app == 'elixir' else '')))
