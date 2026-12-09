#!/usr/bin/env python3
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
"""Count Common Test results from osv_ct_hook console lines, for OSv and Linux.

    summarize.py OSV_DIR LINUX_DIR [LINUX_DIST_DIR] > report.md

OSV_DIR holds the boot-N.console files of run-suite.py, each LINUX dir the
console.log of run-linux.sh.  Every test case is keyed by (suite, group,
case).  A case is passed or failed by its TC_END status, skipped by a SKIP
line, and "crashed" when its TC_START is the last event of a boot that did
not reach APP_DONE: the guest stopped while it ran.  The SKIP the next boot
records for such a case is not counted as a skip.  Config functions
(init_per_*, end_per_*) are not test cases, as in Common Test's own counts.
The report lists the totals and every case whose OSv outcome differs from
Linux, with the crash cause line (the first Assertion/fault line after the
case started) or the failure reason.
"""
import os
import re
import sys

# A console line that names why the guest stopped.  Program output can break
# up OSv's own message, so the symbolized backtrace frames count too.
CAUSE = re.compile(r"Assertion failed: |page fault|general protection fault|^Aborted$|"
                   r"synchronous exception|<linux_sendmsg\+|<mmu::mremap|"
                   r"^Writer crashed \(epipe\)$")
STOPPED = "stopped the system in an earlier boot"


WHOLE = "(whole suite)"


def is_config(name):
    return name.startswith("init_per_") or name.startswith("end_per_")


def parse(files):
    """Return {key: (outcome, detail)} over console files in boot order."""
    res = {}
    for path in files:
        cur = None
        suite = None
        cause = None
        done = False
        with open(path, errors="replace") as f:
            for line in f:
                line = line.rstrip("\n")
                if not line.startswith("OSVCT "):
                    if (cur or suite) and cause is None and CAUSE.search(line):
                        cause = line.strip()
                    if cur and cause and "<mmu::mremap" in line and "mmu::mremap" not in cause:
                        cause += " (in mmu::mremap)"
                    fault = "<osv::handle_mmap_fault" in line and "handle_mmap" not in (cause or "")
                    if (cur or suite) and cause and fault:
                        cause += " (in handle_mmap_fault)"
                    continue
                w = line.split(" ", 5)
                ev = w[1]
                if ev == "SUITE_START" and len(w) >= 3:
                    suite = w[2]
                    cause = None
                elif ev == "SUITE_END" or (ev in ("SKIP", "FAIL") and len(w) >= 4
                                           and w[3] == "init_per_suite"):
                    # Common Test reports no suite end after a skipped or failed init_per_suite.
                    suite = None
                elif ev == "TC_START" and len(w) >= 5:
                    cur = (w[2], w[4], w[3])
                    cause = None
                elif ev == "TC_END" and len(w) >= 6:
                    key = (w[2], w[4], w[3])
                    st = w[5]
                    if st == "ok":
                        res[key] = ("pass", "")
                    elif st.startswith("{skipped") or st.startswith("{auto_skipped"):
                        res[key] = ("skip", st[:200])
                    else:
                        res[key] = ("fail", st[:300])
                    cur = None
                elif ev == "FAIL" and len(w) >= 5:
                    key = (w[2], w[4], w[3])
                    if not is_config(w[3]):
                        res[key] = ("fail", (w[5] if len(w) > 5 else "")[:300])
                elif ev == "SKIP" and len(w) >= 5:
                    key = (w[2], w[4], w[3])
                    why = w[5] if len(w) > 5 else ""
                    if not is_config(w[3]) and STOPPED not in why and key not in res:
                        res[key] = ("skip", why[:200])
                elif ev == "APP_DONE":
                    done = True
        if (cur or suite) and not done and cause is None:
            cause = interleaved_cause(path)
        if cur and not done:
            res[cur] = ("crash", cause or "guest stopped (no cause line)")
        elif suite and not done:
            # The guest stopped in the suite but outside any test case (init_per_suite or
            # before it); the suite's cases never ran.  WHOLE marks the key; main() reports
            # these suites on their own.
            res[(suite, "-", WHOLE)] = ("crash", cause or "guest stopped (no cause line)")
    return res


def interleaved_cause(path):
    """Name the stop when OSv's message is mixed into program output character by character.

    OSv and the emulator write the console at once, so the assertion text can
    end up interleaved with Erlang's output and match no line.  The
    symbolized frame of the failing call survives as a whole token once the
    newlines are taken out, or failing that its symbol name with other
    characters between its letters (the run of a regex over the text).
    """
    with open(path, errors="replace") as f:
        text = f.read().replace("\n", "")
    m = re.search(r"<(linux_sendmsg|sendmsg|mmu::mremap)\+[0-9]+>", text)
    if m:
        return "frame %s in the interleaved console output" % m.group(0)
    for sym in ("linux_sendmsg", "mmu::mremap"):
        if re.search(".{0,3}".join(re.escape(c) for c in "<" + sym + "+"), text):
            return "frame <%s+...> interleaved with program output" % sym
    return None


# Known causes of a stopped guest, by the line that names them.
KNOWN = [("sendmsg() with ancillary data", "linux_sendmsg"),
         ("sendmsg() with ancillary data", "msg->msg_control =="),
         ("sendmsg() with ancillary data", "<sendmsg+"),
         ("sendmsg() with ancillary data", "<linux_sendmsg+"),
         ("mremap() move of a MAP_FIXED mapping", "mmu::mremap"),
         ("general protection fault", "general protection"),
         ("application fault with no handler (handle_mmap_fault)", "handle_mmap_fault"),
         ("a port program took the emulator's stdout (dup2 onto fd 1)", "Writer crashed (epipe)"),
         ("guest stopped with no cause line", "no cause line")]


def classify(detail):
    for name, pat in KNOWN:
        if pat in detail:
            return name
    return "other: " + detail[:120]


def crash_causes(res):
    c = {}
    for o, d in res.values():
        if o == "crash":
            k = classify(d)
            c[k] = c.get(k, 0) + 1
    return c


def counts(res):
    c = {"pass": 0, "fail": 0, "skip": 0, "crash": 0}
    for o, _ in res.values():
        c[o] += 1
    c["run"] = c["pass"] + c["fail"] + c["crash"]
    return c


def boots(d):
    fs = [f for f in os.listdir(d) if re.match(r"boot-\d+\.console$", f)]
    return [os.path.join(d, f) for f in sorted(fs, key=lambda x: int(x[5:-8]))]


def row(name, c):
    return "| %s | %d | %d | %d | %d | %d |" % (name, c["run"], c["pass"], c["fail"] + c["crash"],
                                              c["skip"], c["crash"])


def main():
    osv = parse(boots(sys.argv[1]))
    lin = parse([os.path.join(sys.argv[2], "console.log")])
    dist = parse([os.path.join(sys.argv[3], "console.log")]) if len(sys.argv) > 3 else None
    print("| arm | run | passed | failed | skipped | of the failed: stopped the guest |")
    print("|---|---|---|---|---|---|")
    print(row("OSv", counts(osv)))
    print(row("Linux, same args", counts(lin)))
    if dist is not None:
        print(row("Linux, distribution on", counts(dist)))
    whole = sorted(k for k in osv if k[2] == WHOLE)
    if whole:
        print()
        print("Suites that stopped the OSv guest outside any test case (counted above as one"
              " stopped case each; their test cases did not run):")
        print()
        for k in whole:
            n = sum(1 for lk in lin if lk[0] == k[0])
            print("- %s (Linux, same args: %d cases): %s" % (k[0], n, classify(osv[k][1])))
    print()
    print("Test cases that stopped the OSv guest, by cause:")
    print()
    for k, v in sorted(crash_causes(osv).items(), key=lambda kv: -kv[1]):
        print("- %d: %s" % (v, k))
    print()
    print("OSv outcome differs from Linux (same args):")
    print()
    whole_suites = {k[0] for k in whole}
    for key in sorted(set(osv) | set(lin)):
        if key[0] in whole_suites:
            continue
        o = osv.get(key, ("absent", ""))
        lo = lin.get(key, ("absent", ""))
        if o[0] != lo[0]:
            print("- %s %s %s: OSv %s, Linux %s. %s" % (key[0], key[1], key[2], o[0], lo[0],
                                                       (o[1] or lo[1]).replace("|", "/")[:300]))


if __name__ == "__main__":
    main()
