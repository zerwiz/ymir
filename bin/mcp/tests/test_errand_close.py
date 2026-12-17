#!/usr/bin/env python3
"""test_errand_close — `ymir_errand close <id>` closes the ERRAND (claim, then stop the seat), never a pane.

The close files the outcome through eindri-acclaim.sh, with `--pr auto` (or the PR the caller names) because
the PR is the evidence of a done close (2026-12-11), then stops the seat with eindri-control.sh exit. `_run`
is replaced so nothing is spawned."""
import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("ymir_mcp", ROOT / "bin" / "mcp" / "ymir-mcp.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

calls = []
m._run = lambda argv, timeout=120: (calls.append([str(a) for a in argv]), "stub")[1]
fails = []


def check(name, ok, got=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f" — got {str(got)[:300]!r}"))
    if not ok:
        fails.append(name)


def flat():
    return [" ".join(c) for c in calls]


m.ymir_errand("close", "e-1", terminal="done", note="shipped")
f = flat()
check("close claims through eindri-acclaim.sh", any("eindri-acclaim.sh e-1 --terminal done --line shipped" in x for x in f), f)
check("a done close proves itself by the errand's PR (--pr auto)", any("eindri-acclaim.sh" in x and "--pr auto" in x for x in f), f)
check("close then stops the seat through eindri-control.sh exit", any("eindri-control.sh exit e-1" in x for x in f), f)
check("close never hands an errand id to seats.sh (a pane door)", not any("seats.sh" in x for x in f), f)

calls.clear()
m.ymir_errand("close", "e-2", terminal="done", pr="https://github.com/zerwiz/ymir/pull/1296")
f = flat()
check("an explicit PR is passed through as the evidence",
      any("eindri-acclaim.sh e-2" in x and "--pr https://github.com/zerwiz/ymir/pull/1296" in x for x in f), f)

calls.clear()
m.ymir_errand("close", "e-3", terminal="failed", note="broke")
f = flat()
check("a failed close carries no PR (no done claim to prove)", not any("--pr" in x for x in f), f)
check("a failed close still stops the seat", any("eindri-control.sh exit e-3" in x for x in f), f)

calls.clear()
out = m.ymir_errand("bogus", "e-4")
check("an unknown action is refused before anything runs", "action must be" in out and not calls, out)
sys.exit(1 if fails else 0)
