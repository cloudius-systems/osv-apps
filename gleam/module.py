#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
from osv.modules import api

erlang = api.require('erlang')

# gleam_stdlib's own test suite (gleam test), compiled to BEAM code on the
# host: gleeunit runs every *_test function and halts with 0 when all pass.
default = api.run('--cwd=/gleam/project ' + erlang.erl(
    '-noshell -pa /gleam/lib/gleam_stdlib/ebin -eval gleam_stdlib_test:main()'))
