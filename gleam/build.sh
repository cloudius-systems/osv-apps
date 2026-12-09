#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Build Gleam programs for the erlang app's Erlang/OTP: fetch the Gleam
# compiler (the official musl release binary for this host), and compile
# gleam_stdlib with its own test suite to BEAM code (gleam build), in the same
# Alpine container as OTP.  The compiler runs here, on the host; only its BEAM
# output goes into the image.
#
# Environment: GLEAM_VERSION (default 1.19.2), STDLIB_VERSION (default
# 1.3.1), CONTAINER (podman or docker).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ERLANG="$(cd "$HERE/../erlang" && pwd)"
GLEAM_VERSION="${GLEAM_VERSION:-1.19.2}"
STDLIB_VERSION="${STDLIB_VERSION:-1.3.1}"
ALPINE=docker.io/library/alpine:3.23
ARCH=$(uname -m)
case "$ARCH" in
x86_64 | aarch64) ;;
*) echo "build.sh: no Gleam release for $ARCH" >&2; exit 1 ;;
esac
GLEAM_TARBALL="gleam-v${GLEAM_VERSION}-${ARCH}-unknown-linux-musl.tar.gz"
GLEAM_URL="https://github.com/gleam-lang/gleam/releases/download/v${GLEAM_VERSION}"
STDLIB_TARBALL="gleam-stdlib-${STDLIB_VERSION}.tar.gz"
STDLIB_SHA256_1_3_1=a072d6f3f399b29b573cb89d70271b3bf495a17353ae00406dc520bc4ff11f1b

CONTAINER="${CONTAINER:-$(command -v podman || command -v docker || true)}"
if [ -z "$CONTAINER" ]; then
	echo "build.sh: needs podman or docker" >&2
	exit 1
fi
[ -x "$ERLANG/ROOTFS/usr/lib/erlang/bin/erl" ] || make -C "$ERLANG" module

cd "$HERE"
mkdir -p "gleam-${GLEAM_VERSION}"
if [ ! -x "gleam-${GLEAM_VERSION}/gleam" ]; then
	wget -q -O "$GLEAM_TARBALL" "$GLEAM_URL/$GLEAM_TARBALL"
	wget -q -O "$GLEAM_TARBALL.sha256" "$GLEAM_URL/$GLEAM_TARBALL.sha256"
	echo "$(cut -d' ' -f1 "$GLEAM_TARBALL.sha256")  $GLEAM_TARBALL" | sha256sum -c -
	tar xzf "$GLEAM_TARBALL" -C "gleam-${GLEAM_VERSION}"
fi
if [ ! -f "$STDLIB_TARBALL" ]; then
	wget -q -O "$STDLIB_TARBALL" \
		"https://github.com/gleam-lang/stdlib/archive/refs/tags/v${STDLIB_VERSION}.tar.gz"
fi
if [ "$STDLIB_VERSION" = 1.3.1 ]; then
	echo "$STDLIB_SHA256_1_3_1  $STDLIB_TARBALL" | sha256sum -c -
fi
[ -d "stdlib-${STDLIB_VERSION}" ] || tar xzf "$STDLIB_TARBALL"

# gleam_stdlib's tests use the copy of gleeunit in its test directory, so the
# build needs no package downloads.  "gleam test" compiles the test modules
# (gleam build does not) and runs them once on Linux; its output, in
# test-linux.log, is the reference for the guest's run.  The script is in single
# quotes because its variables belong to the container's shell.
# shellcheck disable=SC2016
"$CONTAINER" run --rm --security-opt label=disable -v "$HERE:/app" \
	-v "$ERLANG/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro" -e HOME=/tmp \
	-e GLEAM_VERSION="$GLEAM_VERSION" -e STDLIB_VERSION="$STDLIB_VERSION" \
	"$ALPINE" sh -euc '
export PATH=/usr/lib/erlang/bin:/app/gleam-$GLEAM_VERSION:$PATH
cd /app/stdlib-$STDLIB_VERSION
gleam --version
gleam test --target erlang > /app/test-linux.log 2>&1 || true
tail -1 /app/test-linux.log
'
echo "build.sh: gleam_stdlib ${STDLIB_VERSION} in stdlib-${STDLIB_VERSION}/build/dev/erlang"
