#!/usr/bin/env python3
#
# Copyright (C) 2026 Greg Burd
#
# This work is open source software, licensed under the terms of the
# BSD license as described in the LICENSE file in the top-level directory.
#
"""Count ExUnit results from osv_ex_run.exs console lines, for OSv and Linux.

    summarize.py OSV_DIR LINUX_DIR > report.md

OSV_DIR holds boot-N.console files, LINUX_DIR a console.log.  A test is keyed
by (module, name).  Its outcome is its TC_END status (pass, fail, excluded,
skipped, invalid); a test whose TC_START is the last event of a boot that did
not reach APP_DONE stopped the guest ("crash").  A module that stopped the
guest between its tests is reported as such; its tests that did not run on
OSv are counted as "not run (module stopped the guest)".  The report lists
the totals and every test whose OSv outcome differs from Linux.
"""
import os
import re
import sys

CAUSE = re.compile(r"Assertion failed[^)]*\)|page fault|general protection|synchronous exception|Aborted")


def parse(files):
    res, stopped_modules = {}, {}
    for path in files:
        cur, cur_mod, cause, done = None, None, None, False
        with open(path, errors="replace") as f:
            for line in f:
                line = line.rstrip("\n")
                if not line.startswith("OSVEX "):
                    m = CAUSE.search(line)
                    if m and cause is None:
                        cause = m.group(0)
                    continue
                w = line.split(" ", 4)
                ev = w[1]
                if ev == "TC_START" and len(w) >= 4:
                    cur = (w[2], w[3])
                    cur_mod = w[2]
                    cause = None
                elif ev == "TC_END" and len(w) >= 5:
                    out = w[4].split(" ", 1)
                    key = (w[2], w[3])
                    o = out[0]
                    # Excluded by the resume filters: an earlier boot decided it.
                    if o == "excluded" and ("module filter" in line or "test filter" in line):
                        continue
                    res[key] = (o, out[1] if len(out) > 1 else "")
                    cur = None
                elif ev == "MODULE_START" and len(w) >= 3:
                    cur_mod = w[2]
                elif ev == "APP_DONE":
                    done = True
        if not done:
            if cur:
                res[cur] = ("crash", cause or "guest stopped")
            elif cur_mod:
                stopped_modules[cur_mod] = cause or "guest stopped"
    return res, stopped_modules


def boots(d):
    fs = [f for f in os.listdir(d) if re.match(r"boot-\d+\.console$", f)]
    return [os.path.join(d, f) for f in sorted(fs, key=lambda x: int(x[5:-8]))]


def counts(res):
    c = {}
    for o, _ in res.values():
        c[o] = c.get(o, 0) + 1
    return c


def main():
    osv, osv_mods = parse(boots(sys.argv[1]))
    lin, _ = parse([os.path.join(sys.argv[2], "console.log")])
    for k in lin:
        if k not in osv and k[0] in osv_mods:
            osv[k] = ("not_run", "module stopped the guest: " + osv_mods[k[0]])
    names = ["pass", "fail", "excluded", "skipped", "invalid", "crash", "not_run"]
    print("| arm | tests | " + " | ".join(names) + " |")
    print("|---|---" + "|---" * len(names) + "|")
    for arm, r in (("OSv", osv), ("Linux", lin)):
        c = counts(r)
        print("| %s | %d | %s |" % (arm, len(r), " | ".join(str(c.get(n, 0)) for n in names)))
    print()
    print("Modules that stopped the OSv guest between tests: %s" % (", ".join(sorted(osv_mods)) or "none"))
    print()
    print("OSv outcome differs from Linux:")
    print()
    for key in sorted(set(osv) | set(lin)):
        o = osv.get(key, ("absent", ""))
        lo = lin.get(key, ("absent", ""))
        if o[0] != lo[0]:
            print("- %s %s: OSv %s, Linux %s. %s" % (key[0], key[1], o[0], lo[0], (o[1] or lo[1])[:200]))


if __name__ == "__main__":
    main()
