#!/usr/bin/env python3
"""split-ledger.py verifies a split from another repository (--source) and through an author map (--mailmap).

An app that leaves the suite (Gimlé) is checked against the suite, not Ymir; and a move that gave a commit's private
address its public form still keeps every commit, which the map proves. Without the map the same move reads as a loss.
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
LEDGER = HERE.parent / "split-ledger.py"


def git(repo, *args, env=None):
    subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True,
                   env={**os.environ, **(env or {})})


def commit(repo, path, text, msg, email, when):
    f = Path(repo) / path
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(text)
    git(repo, "add", path)
    git(repo, "commit", "-q", "-m", msg, env={"GIT_AUTHOR_NAME": "a", "GIT_AUTHOR_EMAIL": email,
                                              "GIT_COMMITTER_NAME": "a", "GIT_COMMITTER_EMAIL": email,
                                              "GIT_AUTHOR_DATE": when, "GIT_COMMITTER_DATE": when})


def verify(*extra):
    p = subprocess.run([sys.executable, str(LEDGER), "verify", "hall", *extra], capture_output=True, text=True)
    return p.returncode, p.stdout


t = Path(tempfile.mkdtemp(prefix="split-source-"))
src, app = t / "suite", t / "hall"
for r in (src, app):
    r.mkdir()
    git(r, "init", "-q")
# the suite: the app's folder, two commits, one from a machine's private address
commit(src, "apps/hall/server.py", "print(1)\n", "hall: the first door", "ops@private.invalid", "2026-01-01T10:00:00Z")
commit(src, "apps/hall/server.py", "print(2)\n", "hall: the second door", "owner@users.noreply.github.com",
       "2026-01-02T10:00:00Z")
commit(src, "docs/fixes/hall/one.md", "a note\n", "docs: a note", "owner@users.noreply.github.com",
       "2026-01-02T11:00:00Z")
# the app's own repo, as the move wrote it: the folder at its root, the private address given its public form
commit(app, "server.py", "print(1)\n", "hall: the first door", "owner@users.noreply.github.com", "2026-01-01T10:00:00Z")
commit(app, "server.py", "print(2)\n", "hall: the second door", "owner@users.noreply.github.com",
       "2026-01-02T10:00:00Z")
mailmap = t / "hall.mailmap"
mailmap.write_text("a <owner@users.noreply.github.com> <ops@private.invalid>\n")

fails = 0


def check(cond, what, out=""):
    global fails
    fails += not cond
    print(("ok   " if cond else "FAIL ") + what + ("" if cond else "\n" + out))


code, out = verify("--repo", str(app), "--source", str(src), "--mailmap", str(mailmap))
check(code == 0 and "nothing lost" in out, "with the map, the move from the suite loses nothing", out)
check('"history","pass"' in out and "through a mailmap" in out, "the history check says the map was used", out)
check("touched the app in suite" in out, "the verdict names the repository the app left", out)
check('"records","pass","1 fix notes in suite' in out, "the suite's fix notes are counted there", out)

code, out = verify("--repo", str(app), "--source", str(src))
check(code == 1 and '"history","FAIL"' in out and "1 not in the app repo" in out,
      "without the map, the re-addressed commit reads as lost", out)

code, out = verify("--repo", str(app), "--source", str(src), "--mailmap", str(t / "absent.mailmap"))
check(code == 2, "a map that is not a file is refused, never ignored", out)

sys.exit(1 if fails else 0)
