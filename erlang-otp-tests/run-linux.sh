#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# The Linux control for run-suite.py: run one OTP application's test suites
# with the same musl build, the same released tests and the same erl
# arguments as the OSv guest (module.py's otp_tests_<app>), in an Alpine
# container on this host, with the same resume loop.
#
#   run-linux.sh APP OUTDIR [--cpus 0-3] [--dist]
#
# --cpus pins the container (rootful podman: rootless podman may lack the
# cpuset controller).  --dist starts the node with epmd and a real
# distribution, which shows what the OSv run misses without it.  The suites'
# OSVCT lines go to OUTDIR/console.log; summarize.py reads them.
set -euo pipefail

THIS_DIR=$(readlink -f "$(dirname "$0")")
ERLANG=$(readlink -f "$THIS_DIR/../erlang")
app=$1 out=$2
shift 2
cpus=0-3 dist=0
while [ $# -gt 0 ]; do
	case $1 in
	--cpus) cpus=$2; shift 2 ;;
	--dist) dist=1; shift ;;
	*) echo "run-linux.sh: unknown option $1" >&2; exit 2 ;;
	esac
done
ERTS=$(cat "$ERLANG/ROOTFS/erts-version")
if [ "$dist" = 1 ]; then
	node="-sname test_server"
else
	node="-sname test_server -start_epmd false -epmd_module osv_no_epmd"
fi

mkdir -p "$out/state"
touch "$out/console.log"
# Common Test writes its logs into the test tree, so each run gets a copy.
[ -d "$out/tests" ] || cp -a "$ERLANG/ROOTFS-tests/tests" "$out/tests"
for i in $(seq 60); do
	grep -q "^OSVCT APP_DONE" "$out/console.log" && break
	# $node is a list of arguments; the log belongs to this user, not root.
	# shellcheck disable=SC2086,SC2024
	sudo -n podman run --rm --security-opt label=disable --cpuset-cpus="$cpus" --memory=12g \
		-v "$ERLANG/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro" \
		-v "$ERLANG/default:/etc/erlang:ro" \
		-v "$THIS_DIR/ebin:/usr/lib/erlang-otp-tests:ro" \
		-v "$(readlink -f "$out/tests"):/tests" \
		-v "$(readlink -f "$out/state"):/otp-tests-state" \
		-v "$(readlink -f "$out/console.log"):/dev/console" \
		-e HOME=/ -e ROOTDIR=/usr/lib/erlang -e BINDIR="/usr/lib/erlang/erts-$ERTS/bin" \
		-e EMU=beam -e PROGNAME=erl -e ERL_INETRC=/etc/erlang/inetrc \
		-e PATH="/usr/lib/erlang/erts-$ERTS/bin:/usr/lib/erlang/bin:/usr/bin:/bin" \
		docker.io/library/alpine:3.23 \
		"/usr/lib/erlang/erts-$ERTS/bin/erlexec" -noshell $node \
		-boot start_sasl -sasl errlog_type error -enable-feature maybe_expr \
		-pz /tests/test_server -pa /usr/lib/erlang-otp-tests \
		-s osv_ct_run main "$app" /tests /otp-tests-state /dev/console \
		> "$out/start-$i.log" 2>&1 < /dev/null || true
done
grep "^OSVCT CT_RESULT" "$out/console.log" || { echo "run-linux.sh: no result" >&2; exit 1; }
