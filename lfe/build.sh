#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Build LFE (Lisp Flavoured Erlang) from its release tarball with the erlang
# app's Erlang/OTP (a musl build, see ../erlang/build.sh), in the same Alpine
# container, and compile LFE's own test suites into rebar3's layout
# (_build/test/lib/lfe), where they expect to run.
#
# Environment: LFE_VERSION (default 2.2.2), CONTAINER (podman or docker).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ERLANG="$(cd "$HERE/../erlang" && pwd)"
LFE_VERSION="${LFE_VERSION:-2.2.2}"
LFE_SHA256_2_2_2=19a51ad759a547c35535f8bbbafd982aab647ebfb15b438d233e4102fd8761a3
ALPINE=docker.io/library/alpine:3.23
TARBALL="lfe-${LFE_VERSION}.tar.gz"

CONTAINER="${CONTAINER:-$(command -v podman || command -v docker || true)}"
if [ -z "$CONTAINER" ]; then
	echo "build.sh: needs podman or docker" >&2
	exit 1
fi
[ -x "$ERLANG/ROOTFS/usr/lib/erlang/bin/erl" ] || make -C "$ERLANG" module

cd "$HERE"
if [ ! -f "$TARBALL" ]; then
	wget -q -O "$TARBALL.tmp" "https://github.com/lfe/lfe/archive/refs/tags/v${LFE_VERSION}.tar.gz"
	mv "$TARBALL.tmp" "$TARBALL"
fi
if [ "$LFE_VERSION" = 2.2.2 ]; then
	echo "$LFE_SHA256_2_2_2  $TARBALL" | sha256sum -c -
fi
[ -d "lfe-${LFE_VERSION}" ] || tar xzf "$TARBALL"

# The script is in single quotes because its variables belong to the
# container's shell.  LFE's own launcher (bin/lfeexec) is C, hence build-base.
# shellcheck disable=SC2016
"$CONTAINER" run --rm --security-opt label=disable -v "$HERE:/app" \
	-v "$ERLANG/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro" -e LFE_VERSION="$LFE_VERSION" \
	"$ALPINE" sh -euc '
apk add -q make bash build-base
export PATH=/usr/lib/erlang/bin:$PATH
cd /app/lfe-$LFE_VERSION
make compile > /app/make.log 2>&1
T=_build/test/lib/lfe
rm -rf _build
mkdir -p $T/test _build/test/logs
cp -a ebin include $T/
bin/lfescript bin/lfec -o $T/test test/*_SUITE.lfe > /app/lfec-ct.log 2>&1
bin/lfescript bin/lfec -o $T/test test/clj-tests.lfe test/maps-tests.lfe > /app/lfec-eunit.log 2>&1
cp -a test/*_SUITE_data $T/test/
'
echo "build.sh: LFE ${LFE_VERSION} in lfe-${LFE_VERSION}"
