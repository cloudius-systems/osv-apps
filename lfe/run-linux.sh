#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# The Linux control for LFE's own test suites: the same build, the same
# Erlang/OTP and the same runner (osv_ct_run project, from the
# erlang-otp-tests app) as module.py's "tests" configuration, in an Alpine
# container, with the same resume loop.
#
#   run-linux.sh OUTDIR [--cpus 0-3]
#
# The runner's OSVCT lines go to OUTDIR/console.log; the erlang-otp-tests
# app's summarize.py compares them with a guest run.
set -euo pipefail

THIS_DIR=$(readlink -f "$(dirname "$0")")
ERLANG=$(readlink -f "$THIS_DIR/../erlang")
TESTS_APP=$(readlink -f "$THIS_DIR/../erlang-otp-tests")
out=$1
shift
cpus=0-3
while [ $# -gt 0 ]; do
	case $1 in
	--cpus) cpus=$2; shift 2 ;;
	*) echo "run-linux.sh: unknown option $1" >&2; exit 2 ;;
	esac
done
src=$(find "$THIS_DIR" -maxdepth 1 -type d -name 'lfe-*' | head -1)
[ -n "$src" ] || { echo "run-linux.sh: build LFE first (make)" >&2; exit 2; }

mkdir -p "$out/state"
touch "$out/console.log"
# The suites write their logs into the tree, so each run gets a copy.
[ -d "$out/lfe" ] || cp -a "$src" "$out/lfe"
for i in $(seq 30); do
	grep -q "^OSVCT APP_DONE" "$out/console.log" && break
	# The log belongs to this user, not root.
	# shellcheck disable=SC2024
	sudo -n podman run --rm --security-opt label=disable --cpuset-cpus="$cpus" --memory=12g \
		-v "$ERLANG/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro" \
		-v "$TESTS_APP/ebin:/usr/lib/erlang-otp-tests:ro" \
		-v "$(readlink -f "$out/lfe"):/lfe" \
		-v "$(readlink -f "$out/state"):/lfe-tests-state" \
		-v "$(readlink -f "$out/console.log"):/dev/console" -w /lfe \
		-e HOME=/ -e LANG=C.UTF-8 -e PATH=/usr/lib/erlang/bin:/usr/bin:/bin \
		docker.io/library/alpine:3.23 /usr/lib/erlang/bin/erl -noshell \
		-sname test_server -start_epmd false -epmd_module osv_no_epmd \
		-pa /usr/lib/erlang-otp-tests -pa /lfe/_build/test/lib/lfe/ebin \
		-pa /lfe/_build/test/lib/lfe/test \
		-s osv_ct_run project lfe /lfe/_build/test/lib/lfe/test /lfe/_build/test/logs \
		/lfe-tests-state /dev/console clj-tests maps-tests \
		> "$out/start-$i.log" 2>&1 < /dev/null || true
done
grep "^OSVCT CT_RESULT" "$out/console.log" || { echo "run-linux.sh: no result" >&2; exit 1; }
