#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
.PHONY: module clean

LFE_VERSION = 2.2.2

# LFE, built with the erlang app's Erlang/OTP (see build.sh), with its tests.
module: lfe-$(LFE_VERSION)/_build/test/lib/lfe/test usr.manifest

lfe-$(LFE_VERSION)/_build/test/lib/lfe/test: build.sh
	LFE_VERSION=$(LFE_VERSION) ./build.sh

usr.manifest: Makefile
	echo '/usr/lib/lfe/**: $${MODULE_DIR}/lfe-$(LFE_VERSION)/_build/test/lib/lfe/**' > $@
	echo '/lfe/_build/**: $${MODULE_DIR}/lfe-$(LFE_VERSION)/_build/**' >> $@
	echo '/lfe/examples/**: $${MODULE_DIR}/lfe-$(LFE_VERSION)/examples/**' >> $@
	echo '/lfe/bin/**: $${MODULE_DIR}/lfe-$(LFE_VERSION)/bin/**' >> $@
	echo '/usr/lib/erlang-otp-tests/**: $${MODULE_DIR}/../erlang-otp-tests/ebin/**' >> $@

clean:
	rm -rf lfe-$(LFE_VERSION) lfe-*.tar.gz usr.manifest *.log
