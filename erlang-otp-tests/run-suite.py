#!/usr/bin/env python3
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
"""Run one OTP application's test suites in an OSv guest, to the end.

    run-suite.py APP OUTDIR [--cpus 4] [--mem 12G] [--idle 1800]
                 [--max-boots 600] [--taskset CPULIST]
                 [--app-dir DIR --config NAME --prefix WORD]

Run from the top of the OSv tree after `./scripts/build image=erlang-otp-tests`.
The image is copied to OUTDIR/run.img and booted again and again with the
command line of module.py's "otp_tests_<APP>" configuration.  In the guest,
osv_ct_run runs the suites with Common Test and records its progress on the
guest's root file system, so each boot resumes where the last one stopped.
This driver watches the console: when the guest stops on a crash pattern, or
prints no event line for --idle seconds, the guest is stopped and the boot is
recorded in OUTDIR/events.tsv with the test case that was running and the
line that names the cause.  The next boot skips that case.  The loop ends when
the guest prints APP_DONE.  Each boot's console is OUTDIR/boot-N.console;
summarize.py turns them into counts.

Another app's runner that follows the same protocol (a configuration that
resumes from its own state, and PREFIX TC_START, TC_END, SUITE_START,
SUITE_END and APP_DONE lines) can use this driver with --app-dir, --config
and --prefix; the elixir app does.
"""
import argparse
import os
import re
import signal
import subprocess
import sys
import threading
import time

APP_DIR = os.path.dirname(os.path.abspath(__file__))
# The line that names why the guest stopped (kept whole in events.tsv).
CAUSE = re.compile(r"Assertion failed: |page fault|general protection fault|^Aborted$|"
                   r"unexpected synchronous exception|Runtime terminating|Crash dump|"
                   r"<linux_sendmsg\+[0-9]+>|^Writer crashed \(epipe\)$")

# Only OSv's own messages: test output can contain words like "Unhandled"
# (gen_server's "** Unhandled message") and must not stop a healthy guest.
CRASH = re.compile(r"Assertion failed: .*\(.*: .*: \d+\)|\[backtrace( symbolized)?\]|"
                   r"page fault outside application|general protection fault|"
                   r"unexpected synchronous exception|^Aborted$|"
                   r"<(__assert_fail|abort|osv::generate_signal)\+[0-9]+>|"
                   # The emulator lost its standard output (a port program's dup2() onto
                   # fd 1 replaced it): the run goes on but reports nothing more.
                   r"^Writer crashed \(epipe\)$|"
                   # Common Test itself died (its group leader went with the stdout above).
                   r"^OSVCT CT_RESULT \S+ \{terminated,")


def image_path():
    """The image scripts/build made for this host's ISA."""
    if os.uname().machine == "aarch64":
        return "build/last/disk.img"
    return "build/last/usr.img"


def cmdline(app_dir, config):
    """The guest command line of @app_dir's module.py configuration @config."""
    out = subprocess.check_output([os.path.join(APP_DIR, "..", "cmdline.sh"), app_dir, config],
                                  text=True)
    return out.strip()


# The letters of an assertion message or backtrace frame, allowing other output between them.
SPLIT = re.compile("|".join(".{0,4}".join(re.escape(c) for c in w)
                            for w in ("msg_control ==", "[backtrace", "<__assert_fail+")))


def interleaved_stop(state):
    """True if the console text since the last event holds an OSv stop message split by output."""
    state["checked"] = True
    return bool(SPLIT.search("".join(state["since"])))


def watch(p, con, state, lock, prefix):
    """Copy the guest console to @con and track the @prefix events in @state."""
    for line in p.stdout:
        con.write(line)
        con.flush()
        line = line.rstrip("\n")
        with lock:
            state["tail"] = (state["tail"] + [line])[-25:]
            state["since"] = (state["since"] + [line])[-400:]
            if line.startswith("OSv v"):
                state["booted"] = True
            if line.startswith(prefix + " "):
                state["last"] = time.time()
                state["since"] = []
                state["checked"] = False
                f = line.split(" ")
                if f[1] == "TC_START":
                    state["cur"] = "%s %s" % (f[2], f[3])
                elif f[1] == "SUITE_START":
                    state["cur"] = "%s init_per_suite" % f[2]
                elif f[1] in ("TC_END", "SUITE_END"):
                    state["cur"] = "-"
                elif f[1] == "APP_DONE":
                    state["done"] = True
            if state["crash"] is None and CRASH.search(line):
                state["crash"] = (time.time(), state["cur"])
            if "cause" not in state and CAUSE.search(line):
                state["cause"] = line


def boot(a, img, cmd, n, ev):
    """Boot once; return how it ended: done, crash, hang, exit or bootfail."""
    run = (["taskset", "-c", a.taskset] if a.taskset else []) + [
        "./scripts/run.py", "-i", img, "-c", str(a.cpus), "-m", a.mem, "--nogdb", "--novnc",
        "-e", cmd]
    con = open(os.path.join(a.out, "boot-%d.console" % n), "w")
    # Its own process group, so that stopping the guest stops QEMU, not only run.py.
    p = subprocess.Popen(run, stdin=subprocess.DEVNULL, start_new_session=True,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                         errors="replace")
    state = {"last": time.time(), "booted": False, "done": False, "crash": None,
             "tail": [], "since": [], "cur": "-"}
    lock = threading.Lock()
    t = threading.Thread(target=watch, args=(p, con, state, lock, a.prefix), daemon=True)
    t.start()
    t0 = time.time()
    kind = None
    while p.poll() is None:
        time.sleep(1)
        with lock:
            now = time.time()
            if not state["booted"] and now - t0 > 90:
                kind = "bootfail"
            elif state["crash"] and now - state["crash"][0] > 3:
                kind = "crash"
            elif now - state["last"] > 120 and not state.get("checked") and interleaved_stop(state):
                # OSv's message can reach the console mixed into program output character
                # by character, so no line matches CRASH; look for it in the joined text.
                state["crash"] = (now, state["cur"])
                state["cause"] = "assertion in sendmsg() (interleaved with program output)"
            elif now - state["last"] > a.idle:
                kind = "hang"
        if kind:
            break
    # Nothing of the group may outlive the boot: the next one needs the image.
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(p.pid, sig)
            p.wait(20)
        except (ProcessLookupError, subprocess.TimeoutExpired):
            pass
    t.join(10)
    con.close()
    with lock:
        # A crash line decides even when the guest halted within the grace period after it.
        if kind is None and state["crash"]:
            kind = "crash"
        if kind is None:
            kind = "done" if state["done"] else ("exit" if state["booted"] else "bootfail")
        cur = state["crash"][1] if kind == "crash" else state["cur"]
        cause = state.get("cause", "-")
        tail = " | ".join(x for x in state["tail"] if not x.startswith("0x"))[-1500:]
    ev.write("%d\t%s\t%s\t%s\t%s\n" % (n, kind, cur, cause.replace("\t", " "),
                                       tail.replace("\t", " ")))
    ev.flush()
    return kind


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("app")
    ap.add_argument("out")
    ap.add_argument("--cpus", type=int, default=4)
    ap.add_argument("--mem", default="12G")
    ap.add_argument("--idle", type=int, default=1800)
    ap.add_argument("--max-boots", type=int, default=600)
    ap.add_argument("--taskset", default="", help="host CPUs for QEMU, e.g. 8-13")
    ap.add_argument("--app-dir", default=APP_DIR, help="app whose module.py has the configuration")
    ap.add_argument("--config", default="", help="configuration (default otp_tests_APP)")
    ap.add_argument("--prefix", default="OSVCT", help="first word of the runner's event lines")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    img = os.path.join(a.out, "run.img")
    if not os.path.exists(img):
        subprocess.check_call(["cp", image_path(), img])
    cmd = cmdline(a.app_dir, a.config or "otp_tests_" + a.app)
    with open(os.path.join(a.out, "meta.txt"), "a") as m:
        head = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
        m.write("osv %s\narch %s\ncpus %d mem %s\ncmdline %s\n" %
                (head, os.uname().machine, a.cpus, a.mem, cmd))
    ev = open(os.path.join(a.out, "events.tsv"), "a")
    n = len([f for f in os.listdir(a.out) if f.startswith("boot-")])
    bootfails = exits = idle = 0
    while n < a.max_boots:
        n += 1
        kind = boot(a, img, cmd, n, ev)
        print("BOOT %d %s" % (n, kind), flush=True)
        if kind == "done":
            break
        bootfails += kind == "bootfail"
        exits += kind == "exit"
        # A boot that starts no test case makes no progress; ten in a row
        # means the runner cannot get past something, so stop and say so.
        with open(os.path.join(a.out, "boot-%d.console" % n), errors="replace") as c:
            idle = 0 if any(x.startswith(a.prefix + " TC_START") for x in c) else idle + 1
        if bootfails >= 5 or exits >= 100 or idle >= 10:
            print("RUN_SUITE_STUCK after boot %d (see events.tsv)" % n, flush=True)
            break
    print("RUN_SUITE_END app=%s boots=%d" % (a.app, n), flush=True)
    return 0 if kind == "done" else 1


if __name__ == "__main__":
    sys.exit(main())
