Elixir on OSv
=============

Elixir 1.20.5 on the erlang app's Erlang/OTP 29.2 (a musl build, see
`../erlang`), with Elixir's own test suites.

Build
-----

    ./scripts/build conf_fork=1 image=elixir
    ./scripts/run.py                           # prints the Elixir and OTP versions
    ./scripts/run.py -e "$(apps/cmdline.sh apps/elixir iex)"   # iex on the console
    apps/elixir/test.sh                        # the smoke check

`build.sh` (run by `make module`) builds the release tarball (SHA-256 checked)
with `make compile` and installs it under `ROOTFS/usr/lib/elixir`, in the same
Alpine container as the erlang app, with that app's OTP.  Elixir is BEAM code
only, so nothing in it is specific to OSv.  `module.py` runs what `bin/elixir`
runs on Linux, without the shell script, and offers an `elixir()` helper.

`test.sh` evaluates a short program (an Agent, a Stream, a map, a module
compiled at run time) and passes when the guest prints `elixir_smoke_ok`.

Elixir's own test suites
------------------------

    make -C apps/elixir tests       # keeps the built source tree with its tests
    ./scripts/build conf_fork=1 fs=zfs image=elixir fs_size_mb=2048
    apps/erlang-otp-tests/run-suite.py elixir /tmp/ex-elixir \
        --app-dir apps/elixir --config tests_elixir --prefix OSVEX
    apps/elixir/tests/run-linux.sh elixir /tmp/ex-elixir-linux --cpus 0-3
    apps/elixir/tests/summarize.py /tmp/ex-elixir /tmp/ex-elixir-linux

The run configurations `tests_elixir`, `tests_ex_unit`, `tests_eex` and
`tests_logger` run `lib/<app>/test` the way `make test_<app>` does: they load
the application's own `test_helper.exs` (with its options and exclusions)
and require its test files, through `tests/osv_ex_run.exs`.  That runner adds
a formatter that prints one `OSVEX` line per test and records each test's
start and end on the guest's root file system, synced, so that
`run-suite.py` (from the erlang-otp-tests app) can boot the guest again
after a stop and skip the test that stopped it.  Tests run one at a time.
`tests/run-linux.sh` runs the same build and runner in an Alpine container
as the reference.

The elixir application's suite has 35 tests that start port programs
(`System.cmd/3`, `Port.open/2`, the `elixir` executable); they are listed in
`tests/port-tests-elixir.txt` (found by tracing `erlang:open_port/2` over a
run on Linux) and set aside, because a port program stops the guest until
OSv can pass file descriptors over a socket pair (see `../erlang/README.md`).
