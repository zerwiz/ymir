#!/usr/bin/env python3
"""split-ledger.py knows an app that lived outside apps/ (the canary in systems/canary, 2026-12-12)."""
import importlib.util
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("split_ledger", HERE.parent / "split-ledger.py")
sl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sl)

fails = 0
for got, want, what in [
    (sl.base_of("smidja-factory"), "apps/smidja-factory", "a bare folder is under apps/"),
    (sl.base_of("systems/canary"), "systems/canary", "a folder with a slash is a path from Ymir's root"),
    (sl.dirs_of("canary"), ["systems/canary"], "the canary's folder"),
    (sl.REPO_PREFIX[("canary", "systems/canary")], "apps/canary/", "where it sits in the plane"),
    (sl.dirs_of("rodd"), ["rodd"], "an app with no row keeps its own name"),
]:
    ok = got == want
    fails += not ok
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f": got {got!r}, wanted {want!r}"))
sys.exit(1 if fails else 0)
