#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Boot the image built with image=gleam and run gleam_stdlib's own test suite;
# it passes when the guest prints gleeunit's "no failures" summary.
THIS_DIR=$(readlink -f "$(dirname "$0")")
CMDLINE=$("$THIS_DIR/../cmdline.sh" "$THIS_DIR")

"$THIS_DIR/../../scripts/tests/test_app.py" -e "$CMDLINE" --line 'tests, no failures'
