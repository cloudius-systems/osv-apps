#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Build Elixir from its release tarball with the erlang app's Erlang/OTP (a
# musl build, see ../erlang/build.sh), and install it under ROOTFS.  Elixir is
# BEAM code only; the build runs in the same Alpine container as OTP's.
#
#   ./build.sh            build and install ROOTFS/usr/lib/elixir
#   ./build.sh tests      also keep the built source tree with its tests in
#                         ROOTFS-tests/elixir, for run-tests.py
#
# Environment: ELIXIR_VERSION (default 1.20.5), CONTAINER (podman or docker).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ERLANG="$(cd "$HERE/../erlang" && pwd)"
ELIXIR_VERSION="${ELIXIR_VERSION:-1.20.5}"
ELIXIR_SHA256_1_20_5=3d99f2e129418800817e0e5a3ce4812c34537a32d50e37578189e90c79de7062
ALPINE=docker.io/library/alpine:3.23
TARBALL="elixir-${ELIXIR_VERSION}.tar.gz"
WANT_TESTS=0
[ "${1:-}" = tests ] && WANT_TESTS=1

CONTAINER="${CONTAINER:-$(command -v podman || command -v docker || true)}"
if [ -z "$CONTAINER" ]; then
	echo "build.sh: needs podman or docker" >&2
	exit 1
fi
[ -x "$ERLANG/ROOTFS/usr/lib/erlang/bin/erl" ] || make -C "$ERLANG" module

cd "$HERE"
if [ ! -f "$TARBALL" ]; then
	wget -q -O "$TARBALL.tmp" \
		"https://github.com/elixir-lang/elixir/archive/refs/tags/v${ELIXIR_VERSION}.tar.gz"
	mv "$TARBALL.tmp" "$TARBALL"
fi
if [ "$ELIXIR_VERSION" = 1.20.5 ]; then
	echo "$ELIXIR_SHA256_1_20_5  $TARBALL" | sha256sum -c -
fi
[ -d "elixir-${ELIXIR_VERSION}" ] || tar xzf "$TARBALL"

# The script is in single quotes because its variables belong to the
# container's shell.
# shellcheck disable=SC2016
"$CONTAINER" run --rm --security-opt label=disable -v "$HERE:/app" \
	-v "$ERLANG/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro" \
	-e ELIXIR_VERSION="$ELIXIR_VERSION" -e WANT_TESTS="$WANT_TESTS" -e LANG=C.UTF-8 \
	"$ALPINE" sh -euc '
apk add -q make bash
export PATH=/usr/lib/erlang/bin:$PATH
cd /app/elixir-$ELIXIR_VERSION
make compile > /app/make.log 2>&1
rm -rf /app/ROOTFS
make install PREFIX=/usr DESTDIR=/app/ROOTFS > /app/install.log 2>&1
if [ "$WANT_TESTS" = 1 ]; then
	rm -rf /app/ROOTFS-tests
	mkdir -p /app/ROOTFS-tests
	cp -a /app/elixir-$ELIXIR_VERSION /app/ROOTFS-tests/elixir
fi
'
echo "build.sh: Elixir ${ELIXIR_VERSION} in ROOTFS/usr/lib/elixir"
