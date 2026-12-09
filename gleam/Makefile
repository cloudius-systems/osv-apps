#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
.PHONY: module

STDLIB_VERSION = 1.3.1
STDLIB = stdlib-$(STDLIB_VERSION)

# gleam_stdlib and its tests, compiled to BEAM code on the host (see build.sh).
module: $(STDLIB)/build/dev/erlang/gleam_stdlib/ebin usr.manifest

$(STDLIB)/build/dev/erlang/gleam_stdlib/ebin: build.sh
	STDLIB_VERSION=$(STDLIB_VERSION) ./build.sh

# gleeunit finds the test modules by listing test/ from the working directory.
usr.manifest: Makefile
	echo '/gleam/lib/**: $${MODULE_DIR}/$(STDLIB)/build/dev/erlang/**' > $@
	echo '/gleam/project/test/**: $${MODULE_DIR}/$(STDLIB)/test/**' >> $@
	echo '/gleam/project/gleam.toml: $${MODULE_DIR}/$(STDLIB)/gleam.toml' >> $@
