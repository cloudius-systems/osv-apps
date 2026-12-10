#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
.PHONY: module tests clean

# Erlang/OTP built against musl (see build.sh), installed under ROOTFS.
module: ROOTFS/erts-version usr.manifest

ROOTFS/erts-version: build.sh smoke/osv_smoke.erl
	./build.sh

# The released OTP test suites, for the erlang-otp-tests app.
tests: build.sh smoke/osv_smoke.erl
	./build.sh tests

usr.manifest: ROOTFS/erts-version
	echo '/usr/lib/erlang/**: $${MODULE_DIR}/ROOTFS/usr/lib/erlang/**' > $@
	echo '/usr/lib/ossl-modules/**: $${MODULE_DIR}/ROOTFS/usr/lib/ossl-modules/**' >> $@
	echo '/usr/lib/libcrypto.so.3: $${MODULE_DIR}/ROOTFS/usr/lib/libcrypto.so.3' >> $@
	echo '/etc/erlang/**: $${MODULE_DIR}/default/**' >> $@
	echo '/usr/lib/erlang-smoke/**: $${MODULE_DIR}/ROOTFS/smoke/**' >> $@

clean:
	rm -rf ROOTFS ROOTFS-tests otp_src_* usr.manifest *.log
