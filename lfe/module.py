#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
from osv.modules import api

erlang = api.require('erlang')
api.require('erlang-otp-tests')

LFE = '-pa /usr/lib/lfe/ebin'

# Read and evaluate an LFE form (a list comprehension), and print the result.
default = api.run(erlang.erl(
    '%s -noshell -eval "{ok, [F]} = lfe_io:read_string('
    '\\"(lists:sum (lc ((<- x (lists:seq 1 100))) x))\\"), '
    'io:format(\\"lfe_ok ~p~n\\", [lfe_eval:expr(F)]), init:stop()."' % LFE))
# The LFE shell on the console.
shell = api.run(erlang.erl('%s -user lfe_init' % LFE))
# LFE's own test suites: the Common Test suites rebar3 runs (make ct) and the
# two eunit modules (make eunit), with the erlang-otp-tests app's runner,
# from rebar3's layout (examples_SUITE finds ../../../../examples from the
# directory Common Test runs in, _build/test/logs/ct_run.*).
tests = api.run('--cwd=/lfe ' + erlang.erl(
    '-noshell -sname test_server -start_epmd false -epmd_module osv_no_epmd '
    '-pa /usr/lib/erlang-otp-tests -pa /lfe/_build/test/lib/lfe/ebin '
    '-pa /lfe/_build/test/lib/lfe/test '
    '-s osv_ct_run project lfe /lfe/_build/test/lib/lfe/test /lfe/_build/test/logs '
    '/lfe-tests-state /dev/console clj-tests maps-tests'))
