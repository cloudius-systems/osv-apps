#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Boot the image built with image=erlang and run the smoke check
# (smoke/osv_smoke.erl): it passes when the guest prints "OSV_SMOKE PASS".
# OTP's own test suites are in the erlang-otp-tests app.
THIS_DIR=$(readlink -f "$(dirname "$0")")
CMDLINE=$("$THIS_DIR/../cmdline.sh" "$THIS_DIR" smoke)

"$THIS_DIR/../../scripts/tests/test_app.py" -e "$CMDLINE" --line 'OSV_SMOKE PASS'
