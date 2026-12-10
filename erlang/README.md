Erlang/OTP on OSv
=================

Erlang/OTP 29.2 (ERTS 17.1.3) built against musl, the C library OSv
provides, with the JIT, running unmodified: OTP's own build system, no
source patches, no launcher library.

Build
-----

`build.sh` (run by `make module`) fetches the OTP release tarball, checks its
SHA-256, and builds it in an Alpine container (podman or docker), where gcc,
g++ and OpenSSL are native musl builds.  Every executable and NIF then needs
only `libc.musl-<arch>.so.1`, which OSv supplies, and OTP's executables are
position independent already.  crypto links OpenSSL statically; the image
also carries OpenSSL's legacy provider (Blowfish, DES, RC2, RC4, MD4) and the
shared `libcrypto.so.3` it needs.

    ./scripts/build conf_fork=1 image=erlang
    ./scripts/run.py                         # prints the system banner
    ./scripts/run.py -e "$(apps/cmdline.sh apps/erlang shell)"   # an Erlang shell
    apps/erlang/test.sh                      # the smoke check

The OSv kernel needs `conf_fork=1`: since OTP 19 the runtime starts its
helper `erl_child_setup` at boot with `fork()` and `execve()` (the "forker"
port), and without fork support the emulator stops right there.

`module.py` builds the command line: OSv starts `erlexec` directly, so the
environment the `erl` shell script sets up on Linux (`ROOTDIR`, `BINDIR`,
`EMU`, `PROGNAME`, `HOME`) is passed with `--env`.  Use its `erl()` helper in
another app's `module.py` (`api.require('erlang').erl('-s mymod start')`).

`test.sh` boots `smoke/osv_smoke.erl`: the OTP release and JIT flavour, the
forker port, 10000 processes, ETS, file I/O, a loopback TCP connection, SHA-256
and AES-256-GCM through crypto, and compiling and loading a module.  It passes
when the guest prints `OSV_SMOKE PASS`.  OTP's own test suites run in the
`erlang-otp-tests` app.

What does not work yet
----------------------

- Port programs: `os:cmd/1`, `open_port({spawn, ...})` and
  `open_port({spawn_executable, ...})`.  The runtime hands each port program
  its pipes over a Unix socket with `sendmsg(SCM_RIGHTS)`, which stops OSv
  until OSv supports ancillary data on socket pairs.  Even then a port program
  that redirects its standard streams would take over the emulator's, until a
  fork child gets its own descriptor table.  There is no `/bin/sh` either, so
  `os:cmd/1` and `{spawn, Command}` need a shell in the image.
- Name resolution through the native resolver (`inet_gethost`, a port
  program).  `default/inetrc` makes the runtime use the hosts file and DNS
  instead.
- `epmd` and distribution.  `erl_child_setup` starts by closing every
  descriptor it does not need; on OSv that closes the emulator's and epmd's
  own descriptors, until a program started with `fork()` and `execve()` keeps
  its own view of the descriptor table.
- os_mon's memsup, disksup and cpu_sup are port programs (see above).
- On aarch64 the JIT runs with one writable and executable mapping of its
  code (`+JMsingle true`, which `module.py` adds), until OSv treats a cache
  maintenance fault on a read-only page as a read.
