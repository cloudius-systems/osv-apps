#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Boot the image built with image=elixir and run the smoke check: it passes
# when the guest prints "elixir_smoke_ok".  Elixir's own test suites are
# described in README.md.
THIS_DIR=$(readlink -f "$(dirname "$0")")
CMDLINE=$("$THIS_DIR/../cmdline.sh" "$THIS_DIR" smoke)

"$THIS_DIR/../../scripts/tests/test_app.py" -e "$CMDLINE" --line 'elixir_smoke_ok'
