#!/usr/bin/env python3
"""test_pin_root — after a flip, a server started from a release runs the new release's doors; a server started from a
checkout keeps its own. Invented releases in a temp folder."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "bin" / "mcp"))
from pin_root import PinRoot  # noqa: E402

fails = []


def check(name, ok, got=None):
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f" — got {str(got)[:300]!r}"))
    if not ok:
        fails.append(name)


with tempfile.TemporaryDirectory() as d:
    base = Path(d).resolve()

    def tree(rel, word):
        t = base / rel
        (t / "bin" / "mcp").mkdir(parents=True)
        (t / "bin" / "mcp" / "ymir-mcp.py").write_text("")
        (t / "bin" / "word.sh").write_text(f"echo {word}\n")
        return t

    old, new, work = tree("releases/aaa", "old"), tree("releases/bbb", "new"), tree("checkout", "mine")
    (base / "current").symlink_to(old)
    pin = base / "pin"
    pin.symlink_to(base / "current")

    root, mine = PinRoot(old, pin), PinRoot(work, pin)

    def door(r):
        return subprocess.run(["bash", str(r / "bin" / "word.sh")], capture_output=True, text=True, cwd=str(r)).stdout.strip()

    check("before the flip, the release it started in", door(root) == "old", door(root))
    (base / "current").unlink()
    (base / "current").symlink_to(new)
    check("after the flip, the new release", door(root) == "new", door(root))
    check("str, Path and fspath agree", str(root) == str(Path(root)) == os.fspath(root) == str(new), str(root))
    check("the name it reports is the new one", root.name == "bbb", root.name)
    check("a checkout keeps its own tree", door(mine) == "mine", door(mine))
    (base / "current").unlink()
    (base / "current").symlink_to(base / "releases" / "gone")
    check("a pin that points nowhere leaves the started release", door(root) == "old", door(root))

sys.exit(1 if fails else 0)
