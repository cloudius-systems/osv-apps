#!/bin/bash
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
# Build Erlang/OTP from its release tarball against musl, the C library OSv
# provides, and install it under ROOTFS/usr/lib/erlang for the image.
#
# The build runs in an Alpine container, where gcc, g++ and OpenSSL are native
# musl builds, so every executable and NIF links against libc.musl-<arch>.so.1
# alone (OSv supplies that soname).  OTP's own build system is used unchanged
# (configure; make; make install): its executables are already position
# independent, which is what OSv loads.
#
#   ./build.sh            build and install ROOTFS
#   ./build.sh tests      also release OTP's test suites to ROOTFS-tests/tests
#                         and build their native helpers (the erlang-otp-tests
#                         app runs them)
#
# Environment: OTP_VERSION (default 29.2), CONTAINER (podman or docker, found
# on PATH), JOBS (default: the number of CPUs).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
OTP_VERSION="${OTP_VERSION:-29.2}"
OTP_SHA256_29_2=b5d2a40c3503c0f2e930e69eb349b50cdf6a52dbcbc56c7efc8c0942dd27d0b1
ALPINE=docker.io/library/alpine:3.23
JOBS="${JOBS:-$(nproc)}"
TARBALL="otp_src_${OTP_VERSION}.tar.gz"
WANT_TESTS=0
[ "${1:-}" = tests ] && WANT_TESTS=1

CONTAINER="${CONTAINER:-$(command -v podman || command -v docker || true)}"
if [ -z "$CONTAINER" ]; then
	echo "build.sh: needs podman or docker to build against musl" >&2
	exit 1
fi

cd "$HERE"
if [ ! -f "$TARBALL" ]; then
	wget -q -O "$TARBALL.tmp" \
		"https://github.com/erlang/otp/releases/download/OTP-${OTP_VERSION}/${TARBALL}"
	mv "$TARBALL.tmp" "$TARBALL"
fi
if [ "$OTP_VERSION" = 29.2 ]; then
	echo "$OTP_SHA256_29_2  $TARBALL" | sha256sum -c -
fi
[ -d "otp_src_${OTP_VERSION}" ] || tar xzf "$TARBALL"

# The steps that run inside the container, with this directory at /app.  The
# install trees are rebuilt from scratch each time, inside the container, so a
# stale file from an earlier version cannot end up in the image.  The script
# is in single quotes because its variables belong to the container's shell.
# shellcheck disable=SC2016
"$CONTAINER" run --rm --security-opt label=disable -v "$HERE:/app" \
	-e OTP_VERSION="$OTP_VERSION" -e JOBS="$JOBS" -e WANT_TESTS="$WANT_TESTS" \
	"$ALPINE" sh -euc '
apk add -q build-base perl ncurses-dev openssl-dev openssl-libs-static zlib-dev linux-headers bash
export ERL_TOP=/app/otp_src_$OTP_VERSION
cd "$ERL_TOP"
# No Java, ODBC or wxWidgets on OSv; zlib is built in.  OpenSSL is linked
# statically into crypto.so.
./configure --prefix=/usr --without-javac --without-odbc --without-wx --without-termcap \
	--enable-builtin-zlib --with-ssl --disable-dynamic-ssl-lib \
	CFLAGS="-O2 -g -fPIC" CXXFLAGS="-O2 -g -fPIC" \
	LDFLAGS="-static-libgcc -static-libstdc++" > /app/configure.log 2>&1
make -j"$JOBS" > /app/make.log 2>&1
rm -rf /app/ROOTFS
make install DESTDIR=/app/ROOTFS > /app/install.log 2>&1
# OpenSSL loads its legacy provider (Blowfish, DES, RC2, RC4, MD4) at run time
# from the directory it was built with; it needs the shared libcrypto.
mkdir -p /app/ROOTFS/usr/lib/ossl-modules
cp /usr/lib/ossl-modules/legacy.so /app/ROOTFS/usr/lib/ossl-modules/
cp /usr/lib/libcrypto.so.3 /app/ROOTFS/usr/lib/
# The smoke check test.sh runs.
mkdir -p /app/ROOTFS/smoke
/app/ROOTFS/usr/lib/erlang/bin/erlc -o /app/ROOTFS/smoke /app/smoke/osv_smoke.erl
if [ "$WANT_TESTS" = 1 ]; then
	rm -rf /app/ROOTFS-tests
	make release_tests TESTROOT=/app/ROOTFS-tests/tests > /app/release_tests.log 2>&1
	# The test helpers name the install root /usr/lib/erlang.
	ln -sfn /app/ROOTFS/usr/lib/erlang /usr/lib/erlang
	export PATH=/app/ROOTFS/usr/lib/erlang/bin:$PATH
	cd /app/ROOTFS-tests/tests/test_server
	# Configure the tests and build their native helpers here: the guest has
	# no make or compiler, so mark the tree as built ("cross").  One helper
	# directory (system_test/ethread_SUITE_data) does not build with musl;
	# the suites this app runs do not use it.
	erl -noshell -eval "ts:install()" -s ts compile_testcases -s init stop \
		> /app/compile_testcases.log 2>&1 || true
	sed -i "s/^{cross,\"no\"}\./{cross,\"yes\"}./" variables
	grep -q "^{cross," variables || echo "{cross,\"yes\"}." >> variables
	# OSv cannot store these non-ASCII test file names in a ZFS image yet.
	find /app/ROOTFS-tests/tests -name "*[! -~]*" -prune -exec rm -rf {} +
fi
'

ERTS="$(find ROOTFS/usr/lib/erlang -maxdepth 1 -name 'erts-*' -printf '%f\n' | sed 's/^erts-//')"
echo "$ERTS" > ROOTFS/erts-version
echo "build.sh: Erlang/OTP ${OTP_VERSION}, ERTS ${ERTS}, in ROOTFS/usr/lib/erlang"
