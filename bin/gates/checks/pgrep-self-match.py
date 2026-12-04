#!/usr/bin/env python3
"""pgrep-self-match.py — refuse a `pgrep -f` whose pattern matches the command line it runs in.

WHY (2026-12-03). `pgrep -f PAT` matches against every process's full command line, its caller's shell
included. Run as `bash -c 'while pgrep -f "cargo build"; do sleep 5; done'` (how an agent's tool runs a
command, and how a skill's snippet gets pasted), the shell's own command line holds "cargo build", so pgrep
always finds that shell: the wait never ends. Two such helper shells were found looping on a dev box,
next to a fork storm. A check that always says "running" is as broken as one that never does.

ONE RULE: the pattern, read as the regex pgrep reads, must not match the text it runs in.
  · --command TEXT   an agent's shell command (the pre-tool seam): the text is the command itself
  · a Markdown file  each line, as an agent would paste it into `bash -c`
  · a script         its own path, which is what its command line holds when it is run
The fixes that pass: `pgrep -f '[c]argo build'` (the bracket never matches its own text), `pgrep -x NAME`,
or a pid file.

    pgrep-self-match.py --command "<shell text>"     # exit 2 with the reason when it self-matches
    pgrep-self-match.py --tree [ROOT]                 # every tracked .sh .bash .py .md (history excluded)
    pgrep-self-match.py FILE…                          # just these files

Exit: 0 clean · 1 a file self-matches (tree/file mode) · 2 a command self-matches (command mode) or bad usage.
A pattern holding a shell variable is skipped: its value is not known here.
"""
# card:
#   id: pgrep-self-match
#   does: refuse a pgrep -f whose pattern matches its own command line (the wait that never ends)
#   when: a pgrep -f wait never ends; check a command or script for a self-matching pattern
#   run: bin/gates/checks/pgrep-self-match.py --command '<text>' | <file>…
#   effect: read
#   test: bin/gates/tests/test_pgrep_self_match.sh
#   reason: no check looked at what a pgrep -f pattern matches; syn-arm-pretool-check only guards kills
# end card
from __future__ import annotations

import os
import re
import shlex
import subprocess
import sys

# pgrep options that take a value (the value is not the pattern)
VALUED = set("dgGPstuUF") | {"--delimiter", "--pgroup", "--group", "--parent", "--session", "--terminal",
                             "--euid", "--uid", "--pidfile", "--signal", "--ns", "--nslist", "--cgroup"}
EXCLUDE = ("docs/fixes/", "docs/contract-history/", "history/")
# path<TAB>pattern<TAB>reason — a quoted example that is meant to self-match (a refused command, a classifier case)
REGISTER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "registers", "pgrep-self-match-exempt.tsv")


def exempt() -> set[tuple[str, str]]:
    try:
        with open(REGISTER, encoding="utf-8") as handle:
            rows = [l.rstrip("\n").split("\t") for l in handle if l.strip() and not l.startswith("#")]
    except OSError:
        return set()
    return {(r[0], r[1]) for r in rows if len(r) >= 3 and r[2].strip()}
SPLIT = re.compile(r"[;&|()`\n]|\$\(")


def patterns(text: str) -> list[str]:
    """Every pattern given to a `pgrep` that has -f, in shell text."""
    out = []
    for segment in SPLIT.split(text):
        if "pgrep" not in segment:
            continue
        try:
            words = shlex.split(segment, comments=False, posix=True)
        except ValueError:
            continue
        for i, w in enumerate(words):
            if os.path.basename(w) != "pgrep":
                continue
            full, pat, j = False, None, i + 1
            while j < len(words):
                a = words[j]
                if a == "--":
                    pat = words[j + 1] if j + 1 < len(words) else None
                    break
                if a.startswith("--"):
                    full = full or a == "--full"
                    if a in VALUED:
                        j += 1
                elif a.startswith("-") and len(a) > 1:
                    full = full or "f" in a[1:]
                    if a[-1] in VALUED:
                        j += 1
                else:
                    pat = a
                    break
                j += 1
            if full and pat:
                out.append(pat)
    return out


def self_matches(pat: str, text: str) -> bool:
    if "$" in pat.replace("\\$", "").rstrip("$"):
        return False  # a shell variable: its value is unknown here
    try:
        return re.search(pat, text) is not None
    except re.error:
        return False


HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1")


def without_heredocs(cmd: str) -> str:
    """The command with every heredoc BODY removed: a body is data written to a file, never run here."""
    out, lines, i = [], cmd.split("\n"), 0
    while i < len(lines):
        line = lines[i]
        out.append(line)
        ends = [m.group(2) for m in HEREDOC.finditer(line)]
        i += 1
        for word in ends:
            while i < len(lines) and lines[i].strip() != word:
                i += 1
            i += 1  # the terminator
    return "\n".join(out)


def check_command(cmd: str) -> list[str]:
    # the pgrep that runs is looked for outside heredoc bodies; what it matches is the whole command line
    return [p for p in patterns(without_heredocs(cmd)) if self_matches(p, cmd)]


def check_file(path: str, rel: str) -> list[str]:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
    except OSError:
        return []
    found = []
    skip = exempt()
    markdown = rel.endswith(".md")
    for n, line in enumerate(lines, 1):
        if "pgrep" not in line:
            continue
        for p in patterns(line):
            if (rel, p) in skip:
                continue
            if markdown:
                hit = self_matches(p, line)
            else:
                hit = self_matches(p, rel) or self_matches(p, os.path.basename(rel))
            if hit:
                where = "its own line" if markdown else "the script's own path"
                found.append(f"{rel}:{n}: pgrep -f '{p}' matches {where} — use '[{p[0]}]{p[1:]}', pgrep -x, or a pid file")
    return found


def tracked(root: str) -> list[str]:
    out = subprocess.run(["git", "-C", root, "ls-files", "*.sh", "*.bash", "*.py", "*.md"],
                         capture_output=True, text=True, check=False).stdout.split("\n")
    return [f for f in out if f and not f.startswith(EXCLUDE) and "/history/" not in f]


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.split("\n")[0])
        return 0 if argv else 2
    if argv[0] == "--command":
        if len(argv) < 2:
            return 2
        hits = check_command(argv[1])
        if hits:
            print(f"refused: pgrep -f '{hits[0]}' matches this very command line, so it always finds its own "
                  f"shell and a wait on it never ends. Use '[{hits[0][0]}]{hits[0][1:]}' (the bracket never matches "
                  f"itself), pgrep -x <name>, or a pid file.", file=sys.stderr)
            return 2
        return 0
    if argv[0] == "--tree":
        root = argv[1] if len(argv) > 1 else os.getcwd()
        files = [(os.path.join(root, f), f) for f in tracked(root)]
    else:
        files = [(f, f) for f in argv]
    found = [line for path, rel in files for line in check_file(path, rel)]
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
