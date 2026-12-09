Erlang/OTP's own test suites on OSv
===================================

Runs the test suites that come with Erlang/OTP (released with `make
release_tests`) in an OSv guest, one OTP application at a time, and the same
suites on Linux with the same build as the reference.

Build
-----

    make -C apps/erlang tests        # OTP plus its released test suites
    ./scripts/build conf_fork=1 fs=zfs image=erlang-otp-tests

`apps/erlang/build.sh tests` releases the suites and builds their native
helpers (test drivers, NIFs, port programs) in the same Alpine container as
OTP itself, because the guest has no compiler or make.

Run
---

    apps/erlang-otp-tests/run-suite.py stdlib /tmp/otp-stdlib    # in the guest
    apps/erlang-otp-tests/run-linux.sh stdlib /tmp/otp-stdlib-linux --cpus 0-3
    apps/erlang-otp-tests/summarize.py /tmp/otp-stdlib /tmp/otp-stdlib-linux

The applications with a run configuration are emulator, kernel, stdlib,
compiler and crypto (`otp_tests_<app>` in `module.py`).  Each boots the guest
and runs the application's test specification (`<app>.spec`) with Common
Test, in the emulator the guest started (`osv_ct_run.erl`).

A test case can stop the whole guest: OSv has one address space, so a fault
the emulator would survive on Linux, or a kernel assertion, ends the boot.
The runner therefore records each suite and test case on the guest's root
file system as it starts and ends (`osv_ct_hook.erl`, synced to disk), and
`run-suite.py` boots the guest again until the application is done.  On each
boot `osv_ct_run` skips what is finished, and skips by name the test case
that was running when the guest stopped (a suite that stopped the guest
outside a test case is skipped as a whole).  `run-suite.py` records every
stop in `events.tsv` with the test case and the line that names the cause;
`summarize.py` counts the results, reports the test cases that stopped the
guest by cause, and lists every test case whose result on OSv differs from
Linux.

`osv_ct_run project` runs another project's Common Test suites and eunit
modules the same way (the lfe app uses it); an eunit module is one unit for
the resume, so a module that stops the guest is skipped as a whole on the next
boot.  `summarize.py` reports a suite that stopped the guest outside any test
case (in `init_per_suite`, say) on its own line, with the number of cases it
has on Linux.  `run-suite.py --app-dir
--config --prefix` drives any runner that resumes like this one (the elixir
app's).

`run-linux.sh` runs the same build, the same suites and the same `erl`
arguments in an Alpine container.  With `--dist` it starts the node with epmd
and real distribution, which shows what the OSv run misses without it.

Differences from a run on Linux
-------------------------------

- The node has a name but no epmd (`osv_no_epmd.erl` stands in for it):
  OSv cannot run epmd next to the emulator yet, because the emulator's helper
  `erl_child_setup` closes descriptors it does not own when it starts (see
  `apps/erlang/README.md`).  Test cases that start peer nodes therefore fail
  at the peer start.
- Test cases that start port programs (`os:cmd/1`, `open_port/2`) stop the
  guest until OSv supports file descriptor passing on socket pairs
  (`apps/erlang/README.md`).
- Names are resolved from the hosts file and DNS (`apps/erlang/default/inetrc`).
- `ts:install()` and the helpers' Makefiles run at build time, not in the
  guest.  Three test data files with non-ASCII names are left out of the
  image: OSv's ZFS image builder cannot create them yet.
