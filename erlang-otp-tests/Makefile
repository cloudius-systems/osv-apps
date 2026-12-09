#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
.PHONY: module clean

ERLANG = $(realpath $(CURDIR)/../erlang)
TESTS = $(ERLANG)/ROOTFS-tests/tests
CONTAINER ?= $(shell command -v podman || command -v docker)
ALPINE = docker.io/library/alpine:3.23

module: ebin/osv_ct_run.beam usr.manifest

# OTP's released test suites, built by the erlang app.
$(TESTS)/test_server/variables:
	$(MAKE) -C $(ERLANG) tests

# The runner modules, compiled by the OTP build itself, in its container.
ebin/osv_ct_run.beam: osv_ct_run.erl osv_ct_hook.erl osv_no_epmd.erl $(TESTS)/test_server/variables
	mkdir -p ebin
	$(CONTAINER) run --rm --security-opt label=disable -v $(ERLANG)/ROOTFS/usr/lib/erlang:/usr/lib/erlang:ro \
		-v $(CURDIR):/app $(ALPINE) /usr/lib/erlang/bin/erlc -o /app/ebin \
		$(addprefix /app/,$(filter %.erl,$^))

usr.manifest: $(TESTS)/test_server/variables
	echo '/tests/**: $${MODULE_DIR}/../erlang/ROOTFS-tests/tests/**' > $@
	echo '/usr/lib/erlang-otp-tests/**: $${MODULE_DIR}/ebin/**' >> $@

clean:
	rm -rf ebin usr.manifest
