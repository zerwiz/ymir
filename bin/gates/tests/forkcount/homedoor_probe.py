#!/usr/bin/env python3
"""homedoor_probe.py <root> — run one Seat.sync() against a stub heart (forkcount fixture)."""
from __future__ import annotations
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT))

from ymir.homedoor import client  # noqa: E402


class StubHeart:
    def __init__(self, head: str):
        self.head = head

    def call(self, path, body=None, raw=False, timeout=None):
        if path == "/health":
            return {"head": self.head}
        raise RuntimeError("stub heart only answers /health")


def main() -> int:
    root = Path(sys.argv[1])
    import subprocess
    head = subprocess.run(["git", "-C", str(root / "home"), "rev-parse", "HEAD"],
                          capture_output=True, text=True, check=True).stdout.strip()
    seat = client.Seat(root / "seat", root / "state", StubHeart(head), "probe")
    seat.sync()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
