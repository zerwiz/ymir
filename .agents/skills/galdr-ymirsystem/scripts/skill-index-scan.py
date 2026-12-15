#!/usr/bin/env python3
"""skill-index-scan.py <root> — the skill index and cited skill paths, in ONE pass.

The compliance gate used to read the Galdr assets line by line in shell and fork `printf|grep|sort`
for every line (tens of thousands of processes per check, most of the gate's wall time). This
asks the same questions over the same files without a process per line.

Output: one TAB-separated line: <real_count> <missing> <extra> <dead_refs>
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

SKILL_REF = re.compile(r"\.agents/skills/[A-Za-z0-9._-]+")
ROW_NAME = re.compile(r'^  "([A-Za-z0-9._-]+)"')
EXEMPT = ("planned", "legacy", "superseded", "removed", "abandoned", "retired", "former", "app-provided")
SKIP_LINE = ("planned", "Planned", "legacy", "Legacy", "superseded", "Superseded",
             "removed", "Removed", "abandoned", "retired", "former")


def main(root_arg: str) -> int:
    root = Path(root_arg)
    skills_dir = root / ".agents" / "skills"
    real = set()
    try:
        for entry in skills_dir.iterdir():
            if (entry / "SKILL.md").is_file():
                real.add(entry.name)
    except OSError:
        pass
    readme = skills_dir / "README.md"
    lines = []
    try:
        lines = readme.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        pass
    rows = [m.group(1) for line in lines if (m := ROW_NAME.match(line))]
    app_provided = set()
    indexed = set()
    for line in lines:
        m = ROW_NAME.match(line)
        if not m:
            continue
        low = line.lower()
        if "app-provided" in low:
            app_provided.add(m.group(1))
        if any(w in low for w in EXEMPT):
            continue
        indexed.add(m.group(1))
    real = sorted(s for s in real if s.lower() not in {a.lower() for a in app_provided})
    indexed = sorted(indexed)
    missing = [s for s in real if s not in indexed]
    extra = [s for s in indexed if s not in real]

    dead = []
    docs = sorted((root / ".agents/skills/galdr-ymirsystem/assets").glob("*.md"))
    brokk = root / ".agents/agents/brokk.md"
    if brokk.is_file():
        docs.append(brokk)
    for doc in docs:
        try:
            text = doc.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for line in text.splitlines():
            if any(word in line for word in SKIP_LINE):
                continue
            for ref in sorted(set(SKILL_REF.findall(line))):
                if ref.endswith(".md"):
                    continue
                name = ref.rsplit("/", 1)[-1]
                if name in app_provided:
                    continue
                if not (root / ref).is_dir():
                    dead.append(ref)
    missing_s = (" ".join(missing) + (" " if missing else ""))
    extra_s = (" ".join(extra) + (" " if extra else ""))
    dead_s = (" " + " ".join(dead)) if dead else ""
    print(f"{len(real)}\t{missing_s}\t{extra_s}\t{dead_s}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: skill-index-scan.py <root>", file=sys.stderr)
        raise SystemExit(2)
    raise SystemExit(main(sys.argv[1]))
