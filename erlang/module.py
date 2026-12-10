#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
import os

from osv.modules import api

# OSv runs erlexec directly; the environment that the erl shell script sets up
# on Linux goes on the command line instead.  The ERTS version comes from the
# build (build.sh writes ROOTFS/erts-version).
_here = os.path.dirname(os.path.abspath(__file__))
_erts_file = os.path.join(_here, 'ROOTFS', 'erts-version')
ERTS_VERSION = open(_erts_file).read().strip() if os.path.exists(_erts_file) else 'unknown'
ROOTDIR = '/usr/lib/erlang'
BINDIR = '%s/erts-%s/bin' % (ROOTDIR, ERTS_VERSION)

# On aarch64 the JIT keeps its code in a single writable and executable
# mapping until OSv treats a cache-maintenance fault on a read-only page as a
# read (see README.md).  The image's architecture is the ARCH scripts/build
# exports, which is not the host's when cross-building.
_arch = os.environ.get('ARCH') or os.uname().machine
_jit = '+JMsingle true ' if _arch == 'aarch64' else ''


def erl(args):
    """Return the OSv command line that runs `erl <args>`."""
    env = ' '.join('--env=%s=%s' % kv for kv in [
        ('HOME', '/'), ('ROOTDIR', ROOTDIR), ('BINDIR', BINDIR), ('EMU', 'beam'),
        ('PROGNAME', 'erl'), ('ERL_INETRC', '/etc/erlang/inetrc')])
    return '%s %s/erlexec %s%s' % (env, BINDIR, _jit, args)


# Print the system banner and stop.
default = api.run(erl('-noshell -eval '
                      '"io:format(\\"~s\\", [erlang:system_info(system_version)])" '
                      '-s init stop'))
# An interactive Erlang shell on the console.
shell = api.run(erl(''))
# The smoke check test.sh runs (smoke/osv_smoke.erl).
smoke = api.run(erl('-noshell -pa /usr/lib/erlang-smoke -s osv_smoke run'))
