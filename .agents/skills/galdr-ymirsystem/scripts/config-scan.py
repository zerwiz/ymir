#!/usr/bin/env python3
"""config-scan.py <root> — the Rule 07 config gate in ONE pass (plan 448, P-0169/P-0163).

The compliance gate used to run sed|grep|head per file for a model/provider value and again
for an absolute user path. On 1,300 files that was ~5,000 processes on every check, and the
hall server's compliance poll paid it repeatedly. This reads the same files and answers the
same two questions with no process per item.

Output (one TAB-separated line):
  clean<TAB><checked>
  bad<TAB><checked><TAB><file>(model) <file>(path) …
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

MODEL = re.compile(
    r'(^|\s)(model|models|default_model|provider|providers)\s*[:=]\s*"?[A-Za-z0-9._-]+/'
    r'(llama\.cpp|llamacpp|opencode-go|apodex|openrouter|lmstudio)/'
    r'|[":=]\s*"(llama\.cpp|llamacpp|opencode-go|apodex|openrouter|lmstudio)/[A-Za-z0-9._@-]+"'
)
ABSPATH = re.compile(
    r'''(^|[\s"'=(:,])/home/[a-z][a-z0-9_-]+/'''
    r'''|(^|[\s"'=(:,])/Users/[A-Za-z][A-Za-z0-9_-]+/'''
    r'''|(^|[\s"'=(:,])[Cc]:\\Users\\'''
)
COMMENT = re.compile(r'(^|\s)#.*$')


def main(root_arg: str) -> int:
    root = Path(root_arg)
    r = subprocess.run(
        ["git", "-C", str(root), "ls-files", "--", "bin/*.sh", "scripts/*.sh",
         ".agents/skills/*/scripts/*", "config/*", "*.json", "*.yaml", "*.yml"],
        capture_output=True)
    listed = r.stdout.decode(errors="replace").splitlines()
    files = []
    for f in listed:
        if not f:
            continue
        if re.search(r'(^|/)(CHANGELOG|assets/reference/|node_modules/|\.yggdrasil/)', f):
            continue
        if re.search(r'\.(example|template)$', f):
            continue
        files.append(f)
    surfaces = [f for f in files if not re.search(r'(^|/)tests?/', f)]
    bad = []
    checked = 0
    for f in surfaces:
        p = root / f
        if not p.is_file():
            continue
        checked += 1
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for line in text.splitlines():
            cleaned = COMMENT.sub("", line)
            if MODEL.search(cleaned):
                bad.append(f"{f}(model)")
                break
    for f in surfaces:
        p = root / f
        if not p.is_file():
            continue
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        hit = False
        for line in text.splitlines():
            if ABSPATH.search(COMMENT.sub("", line)):
                hit = True
                break
        if hit:
            bad.append(f"{f}(path)")
    if bad:
        print("bad\t" + str(checked) + "\t" + " ".join(bad))
        return 1
    print("clean\t" + str(checked))
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: config-scan.py <root>", file=sys.stderr)
        raise SystemExit(2)
    raise SystemExit(main(sys.argv[1]))
