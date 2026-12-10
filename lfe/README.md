LFE on OSv
==========

LFE (Lisp Flavoured Erlang) 2.2.2 on the erlang app's Erlang/OTP 29.2, with
LFE's own test suites.

    ./scripts/build conf_fork=1 image=lfe
    ./scripts/run.py                        # evaluates an LFE form
    ./scripts/run.py -e "$(apps/cmdline.sh apps/lfe shell)"   # the LFE shell
    apps/lfe/test.sh                        # passes on "lfe_ok 5050"

`build.sh` (run by `make module`) builds the release tarball (SHA-256 checked)
with LFE's own `make compile`, with the erlang app's OTP in the same Alpine
container, and compiles LFE's Common Test suites and eunit modules into
rebar3's layout (`_build/test/lib/lfe`), where they expect to run.

LFE's own test suites
---------------------

    ./scripts/build conf_fork=1 fs=zfs image=lfe fs_size_mb=2048
    apps/erlang-otp-tests/run-suite.py lfe /tmp/lfe --app-dir apps/lfe --config tests
    apps/lfe/run-linux.sh /tmp/lfe-linux --cpus 0-3
    apps/erlang-otp-tests/summarize.py /tmp/lfe /tmp/lfe-linux

The `tests` configuration runs the suites rebar3 runs (`make ct`: every
`test/*_SUITE.lfe`) and the two eunit modules (`make eunit`) with the
erlang-otp-tests app's runner (`osv_ct_run project`), which records each test
case and resumes after a stop like the OTP suites do.  `run-linux.sh` runs the
same build and runner in an Alpine container.  Six test cases start port
programs (`examples_SUITE` runs LFE scripts, `lfe_init_SUITE` spawns
`bin/lfe`); they stop the guest until OSv can pass file descriptors over a
socket pair (see `../erlang/README.md`).
