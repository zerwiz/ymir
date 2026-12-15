#!/usr/bin/env python3
"""fixture for forkcount: a heart home and a seat holding N files that are not shipped."""
from __future__ import annotations
import json
import subprocess
import sys
from pathlib import Path


def git(path, *args):
    subprocess.run(["git", "-C", str(path), "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
                   check=True, capture_output=True)


def main() -> int:
    root, n = Path(sys.argv[1]), int(sys.argv[2])
    home = root / "home"
    home.mkdir(parents=True)
    git(home, "init", "-q", "-b", "main")
    (home / "hodd").mkdir()
    (home / "hodd" / "notes.md").write_text("base\n")
    git(home, "add", "-A")
    git(home, "commit", "-qm", "base")
    seat = root / "seat"
    subprocess.run(["git", "clone", "-q", str(home), str(seat)], check=True)
    state = root / "state"
    state.mkdir()
    held = {}
    (seat / "hodd" / "held").mkdir(parents=True)
    for i in range(n):
        rel = f"hodd/held/{i}.md"
        (seat / rel).write_text(f"only here {i}\n")
        held[rel] = "absent"
    (state / "state.json").write_text(json.dumps({"held": held, "known": {}, "refreshed_at": 0, "seq": 0}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
