#!/usr/bin/env python3
"""test_errand_close — `ymir_errand close <id>` closes the ERRAND (claim, then stop the seat), never a pane.

It used to run `seats.sh close <errand-id> <terminal> <note>`; seats.sh takes a pane id, so every close answered
"no such pane" and left no record. The door now goes through eindri-acclaim.sh then eindri-control.sh, as the pi
and opencode doors do. `_run` is replaced so nothing is spawned."""
import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("ymir_mcp", ROOT / "bin" / "mcp" / "ymir-mcp.py")
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)

calls = []
m._run = lambda argv, timeout=120: (calls.append(argv), "stub")[1]
fails = []


def check(name, ok, got=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f" — got {str(got)[:300]!r}"))
    if not ok:
        fails.append(name)


m.ymir_errand("close", "e-1", terminal="done", note="shipped", evidence="true\nfalse")
flat = [" ".join(map(str, c)) for c in calls]
check("close claims through eindri-acclaim.sh", any("eindri-acclaim.sh e-1 --terminal done --line shipped" in f for f in flat), flat)
check("close carries each evidence line", any("--evidence true --evidence false" in f for f in flat), flat)
check("close then stops the seat through eindri-control.sh exit", any("eindri-control.sh exit e-1" in f for f in flat), flat)
check("close never hands an errand id to seats.sh (a pane door)", not any("seats.sh" in f for f in flat), flat)
calls.clear()
check("a bad terminal is refused before anything runs", "terminal must be" in m.ymir_errand("close", "e-1", terminal="bogus") and not calls)
sys.exit(1 if fails else 0)
