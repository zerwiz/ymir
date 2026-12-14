#!/usr/bin/env python3
"""context_gauge.py — how much a seat loads before it reads its task, and whether that is right (plan 358, Part 1).

  context-gauge.sh [--kind helm|coder|judge|scout] [--dir <project>] [--brief <file>] [--json]

Measured: the contract files (with their @imports; a file loaded twice is bloat), the skill descriptions listed, the
MCP servers configured (and those never called in this project's recent sessions) and the brief. Not measured: the
harness's own prompt, tool schemas and hook output. Tokens are estimated as characters / 4.
Budgets: $YMIR_HOME/config/context-budget.yaml, else .agents/config/context-budget.yaml.example.
Exit: 0 every source within budget · 1 bloat or too little · 2 usage
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SESSIONS = 10  # how many recent sessions "never called" looks back over


def tokens(text: str) -> int:
    return len(text) // 4


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def contract(user: Path, project: Path) -> dict:
    seen: dict = {}

    def load(path: Path, depth: int = 0) -> None:
        real = path.resolve()
        if not real.is_file() or depth > 5:
            return
        entry = seen.setdefault(str(real), {"name": str(real), "tokens": tokens(read(real)), "times": 0})
        entry["times"] += 1
        for ref in re.findall(r"(?m)^@(\S+)", read(real)):
            target = Path(os.path.expanduser(ref))
            load(target if target.is_absolute() else real.parent / target, depth + 1)

    load(user / ".claude" / "CLAUDE.md")
    load(project / "CLAUDE.md")
    if not (project / "CLAUDE.md").is_file():
        load(project / "AGENTS.md")
    items = list(seen.values())
    total = sum(i["tokens"] * i["times"] for i in items)
    twice = [f"{Path(i['name']).name} loaded {i['times']} times" for i in items if i["times"] > 1]
    return {"value": total, "items": items, "bloat": twice}


def skills(user: Path, project: Path) -> dict:
    items = []
    for shelf in (user / ".claude" / "skills", project / ".claude" / "skills"):
        for f in sorted(shelf.glob("*/SKILL.md")):
            front = read(f).split("---", 2)
            text = front[1] if len(front) > 2 else ""
            items.append({"name": f.parent.name, "tokens": tokens(text)})
    return {"value": sum(i["tokens"] for i in items), "items": items, "bloat": []}


def mcp(user: Path, project: Path) -> dict:
    names: set = set()
    for f in (user / ".claude.json", project / ".mcp.json"):
        try:
            names |= set((json.loads(read(f) or "{}").get("mcpServers") or {}))
        except ValueError:
            continue
    log = user / ".claude" / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(project))
    recent = sorted(log.glob("*.jsonl"), key=lambda p: p.stat().st_mtime, reverse=True)[:SESSIONS]
    called: set = set()
    for f in recent:
        called |= set(re.findall(r'"name":\s*"mcp__(.+?)__', read(f)))
    idle = sorted(names - called) if recent else []
    return {"value": len(names), "unit": "servers", "items": sorted(names),
            "bloat": [f"never called: {', '.join(idle)}"] if idle else []}


def budgets(home: str) -> dict:
    import yaml
    for f in (Path(home) / "config" / "context-budget.yaml", ROOT / ".agents" / "config" / "context-budget.yaml.example"):
        if f.is_file():
            return (yaml.safe_load(read(f)) or {}).get("kinds") or {}
    return {}


def main() -> None:
    ap = argparse.ArgumentParser(prog="context-gauge.sh")
    ap.add_argument("--kind", default="coder")
    ap.add_argument("--dir", default=".")
    ap.add_argument("--brief", default="")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()
    kinds = budgets(os.environ.get("YMIR_HOME", ""))
    if args.kind not in kinds:
        sys.stderr.write(f"error: no budget for kind {args.kind}\nhelp: one of {', '.join(kinds)}\n")
        raise SystemExit(2)
    user, project = Path(os.environ.get("HOME") or Path.home()), Path(args.dir).resolve()
    text = read(Path(args.brief)) if args.brief else ""
    sources = {"contract": contract(user, project), "skills": skills(user, project), "mcp": mcp(user, project),
               "brief": {"value": tokens(text), "items": [args.brief] if args.brief else [], "bloat": []}}
    found = False
    for name, s in sources.items():
        limit = kinds[args.kind].get(name) or {}
        why = list(s["bloat"])
        verdict = "viable"
        if s["value"] > limit.get("ceiling", 10 ** 9):
            verdict, why = "bloat", why + [f"over the ceiling of {limit['ceiling']}"]
        elif s["value"] < limit.get("floor", 0):
            verdict, why = "too-little", why + [f"under the floor of {limit['floor']}: the agent will guess"]
        elif why:
            verdict = "bloat"
        s.update(verdict=verdict, why="; ".join(why))
        found = found or verdict != "viable"
    if args.json:
        print(json.dumps({"kind": args.kind, "dir": str(project), "sources": sources}))
    else:
        print("context[%d]{source,size,unit,verdict,why}:" % len(sources))
        for name, s in sources.items():
            print(f'  "{name}",{s["value"]},"{s.get("unit", "tokens")}","{s["verdict"]}","{s["why"]}"')
    raise SystemExit(1 if found else 0)


if __name__ == "__main__":
    main()
