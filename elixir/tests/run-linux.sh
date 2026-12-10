#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# The Linux control for Elixir's own test suites: run one Elixir application's
# tests (lib/APP/test) with the same build, the same Erlang/OTP and the same
# runner (osv_ex_run.exs) as the OSv guest, in an Alpine container, with the
# same resume loop.
#
#   run-linux.sh APP OUTDIR [--cpus 0-3]
#
# The runner's OSVEX lines go to OUTDIR/console.log; summarize.py reads them.
set -euo pipefail

THIS_DIR=$(readlink -f "$(dirname "$0")")
APP_DIR=$(readlink -f "$THIS_DIR/..")
ERLANG=$(readlink -f "$APP_DIR/../erlang")
app=$1 out=$2
shift 2
cpus=0-3
while [ $# -gt 0 ]; do
	case $1 in
	--cpus) cpus=$2; shift 2 ;;
	*) echo "run-linux.sh: unknown option $1" >&2; exit 2 ;;
	esac
done
ports=""
[ -f "$THIS_DIR/port-tests-$app.txt" ] && ports="/elixir-tests/port-tests-$app.txt"

mkdir -p "$out/state"
touch "$out/console.log"
# The tests write into their source tree, so each run gets a copy.
[ -d "$out/elixir" ] || cp -a "$APP_DIR/ROOTFS-tests/elixir" "$out/elixir"
for i in $(seq 30); do
	grep -q "^OSVEX APP_DONE" "$out/console.log" && break
	# $ports is empty or one word; the log belongs to this user, not root.
	# shellcheck disable=SC2024,SC2086
	sudo -n podman run --rm --security-opt label=disable --cpuset-cpus="$cpus" --memory=12g \
		-v "$ERLANG/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro" \
		-v "$ERLANG/default:/etc/erlang:ro" \
		-v "$THIS_DIR:/elixir-tests:ro" \
		-v "$(readlink -f "$out/elixir"):/elixir" \
		-v "$(readlink -f "$out/state"):/elixir-tests-state" \
		-v "$(readlink -f "$out/console.log"):/dev/console" \
		-e HOME=/ -e LANG=C.UTF-8 -e ERL_INETRC=/etc/erlang/inetrc \
		-e PATH=/usr/lib/erlang/bin:/usr/bin:/bin \
		docker.io/library/alpine:3.23 /usr/lib/erlang/bin/erl -noshell \
		-elixir_root /elixir/lib -pa /elixir/lib/elixir/ebin -s elixir start_cli \
		-extra -r /elixir-tests/osv_ex_run.exs -- "$app" /elixir /elixir-tests-state /dev/console \
		$ports > "$out/start-$i.log" 2>&1 < /dev/null || true
done
grep "^OSVEX APP_DONE" "$out/console.log" || { echo "run-linux.sh: no result" >&2; exit 1; }
