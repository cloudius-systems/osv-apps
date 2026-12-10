#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
from osv.modules import api

erlang = api.require('erlang')


# The OTP applications whose released test suites run-suite.py can run, one
# run configuration each: otp_tests_<app>.  The node is distributed (a name,
# so Common Test's node helpers find it alive) but has no epmd: OSv cannot
# start epmd next to the emulator yet (see README.md), and osv_no_epmd stands
# in for it, so tests that start peer nodes fail at the peer start.
def _otp_tests(app):
    return api.run(erlang.erl(
        '-noshell -sname test_server -start_epmd false -epmd_module osv_no_epmd '
        '-boot start_sasl -sasl errlog_type error -enable-feature maybe_expr '
        '-pz /tests/test_server -pa /usr/lib/erlang-otp-tests '
        '-s osv_ct_run main %s /tests /otp-tests-state /dev/console' % app))


otp_tests_emulator = _otp_tests('emulator')
otp_tests_kernel = _otp_tests('kernel')
otp_tests_stdlib = _otp_tests('stdlib')
otp_tests_compiler = _otp_tests('compiler')
otp_tests_crypto = _otp_tests('crypto')

default = otp_tests_stdlib
