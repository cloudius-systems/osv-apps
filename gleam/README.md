Gleam on OSv
============

Gleam programs run on OSv as BEAM code on the erlang app's Erlang/OTP 29.2.
This app builds gleam_stdlib 1.3.1 with its own test suite and runs that
suite in the guest.

    ./scripts/build conf_fork=1 image=gleam
    apps/gleam/test.sh            # gleam_stdlib's tests; passes on "no failures"

`build.sh` (run by `make module`) fetches the Gleam 1.19.2 compiler (the
official musl release binary for the host, checked against the release's
SHA-256 file) and the gleam_stdlib release tarball (SHA-256 checked), and runs
`gleam test --target erlang` in the erlang app's Alpine container with that
app's OTP.  That compiles the library and its tests to BEAM code and runs them
once on Linux (`test-linux.log`, the reference).  The compiler runs on the
host only; the image carries the compiled modules, the project's `test/`
directory and `gleam.toml`, because gleeunit finds the test modules by listing
`test/` from the working directory.

The guest runs `gleam_stdlib_test:main()`, the entry point `gleam test` runs.
No workaround is needed beyond the erlang app's (`+JMsingle true` on aarch64).
