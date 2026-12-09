#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
.PHONY: module tests clean

# Elixir, built with the erlang app's Erlang/OTP (see build.sh).
module: ROOTFS/usr/lib/elixir/bin/elixir usr.manifest

ROOTFS/usr/lib/elixir/bin/elixir: build.sh
	./build.sh

# Elixir's source tree with its own test suites, for run-tests.py.
tests: build.sh
	./build.sh tests

usr.manifest: ROOTFS/usr/lib/elixir/bin/elixir
	echo '/usr/lib/elixir/**: $${MODULE_DIR}/ROOTFS/usr/lib/elixir/**' > $@
	if [ -d ROOTFS-tests/elixir ]; then \
		echo '/elixir/**: $${MODULE_DIR}/ROOTFS-tests/elixir/**' >> $@; \
		echo '/elixir-tests/**: $${MODULE_DIR}/tests/**' >> $@; \
	fi

clean:
	rm -rf ROOTFS ROOTFS-tests elixir-* usr.manifest *.log
