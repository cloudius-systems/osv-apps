#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Boot the image built with image=lfe, read and evaluate an LFE form, and pass
# when the guest prints "lfe_ok 5050".  LFE's own test suites: see README.md.
THIS_DIR=$(readlink -f "$(dirname "$0")")
CMDLINE=$("$THIS_DIR/../cmdline.sh" "$THIS_DIR")

"$THIS_DIR/../../scripts/tests/test_app.py" -e "$CMDLINE" --line 'lfe_ok 5050'
