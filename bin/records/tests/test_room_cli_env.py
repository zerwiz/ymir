#!/usr/bin/env python3
"""room-cli is called with IPv4 first, and an operator's own NODE_OPTIONS are kept (P-0090)."""
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import project_copies as pc  # noqa: E402

fails = 0


def check(ok, what):
    global fails
    fails += not ok
    print(("ok   " if ok else "FAIL ") + what)


os.environ.pop("NODE_OPTIONS", None)
check(pc.room_cli_env()["NODE_OPTIONS"] == "--dns-result-order=ipv4first",
      "room-cli gets --dns-result-order=ipv4first")
os.environ["NODE_OPTIONS"] = "--max-old-space-size=512"
merged = pc.room_cli_env()["NODE_OPTIONS"]
check("--max-old-space-size=512" in merged and "--dns-result-order=ipv4first" in merged,
      "the operator's NODE_OPTIONS are kept beside it")
os.environ["NODE_OPTIONS"] = "--dns-result-order=ipv4first"
check(pc.room_cli_env()["NODE_OPTIONS"].count("--dns-result-order=ipv4first") == 1,
      "the option is added only once")

seen = {}


def fake_run(args, **kw):
    seen.update(kw.get("env") or {})
    return 0, '{"thread":{"id":"thr_x","archivedAt":null}}'


real_run = pc.run
pc.run = fake_run
try:
    out = pc.blocker({"path": "/tmp/throwaway", "made_by": "cloudroom:thr_x"}, [])
finally:
    pc.run = real_run
check("--dns-result-order=ipv4first" in seen.get("NODE_OPTIONS", ""),
      "the project-ledger door passes the env to room-cli")
check("open" in out, "the blocker still reads the thread answer")

sys.exit(1 if fails else 0)
