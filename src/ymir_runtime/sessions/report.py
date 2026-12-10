"""`report` — failure rate by seat, project, tool, script, model and day, and the error kinds."""

from __future__ import annotations

import json
import time
from pathlib import Path
from typing import Iterable

DIMENSIONS = ("seat", "harness", "project", "tool", "script", "model", "day")
PUBLIC_TOOLS = {"bash", "read", "edit", "write", "grep", "glob", "find", "ls", "apply_patch", "write_stdin",
                "update_plan", "view_image", "web_search", "WebSearch", "WebFetch", "Agent", "Task", "Skill",
                "ToolSearch", "TodoWrite", "TaskCreate", "TaskUpdate", "AskUserQuestion", "todo", "mcp",
                "fetch_content", "mcp__well", "mcp__skuld", "mcp__bolthorn", "mcp__snotra", "mcp__trello"}


def load(sources: Iterable[Path]) -> list[dict]:
    rows = []
    for source in sources:
        files = sorted(source.glob("*.ndjson")) if source.is_dir() else [source]
        for path in files:
            if not path.is_file():
                continue
            with path.open(encoding="utf-8") as handle:
                rows += [json.loads(line) for line in handle if line.strip()]
    return rows


def _table(calls: list[dict], dimension: str) -> list[dict]:
    counts: dict[str, list[int]] = {}
    for call in calls:
        if dimension == "script":
            keys = call.get("scripts") or []
        elif dimension == "day":
            keys = [call.get("ts", "")[:10]]
        else:
            keys = [call.get(dimension) or "(none)"]
        for key in keys:
            row = counts.setdefault(key, [0, 0])
            row[0] += 1
            row[1] += bool(call["is_error"])
    rows = [{dimension: k, "calls": n, "failed": f, "rate": round(100 * f / n, 1)} for k, (n, f) in counts.items()]
    if dimension == "day":
        return sorted(rows, key=lambda r: r["day"])
    return sorted(rows, key=lambda r: (-r["calls"], r[dimension]))


def build(rows: list[dict], days: float | None = None) -> dict:
    unique = {(r["seat"], r["sid"], r["event_id"]): r for r in rows if r.get("kind") == "call"}
    calls = list(unique.values())
    if days is not None:
        since = time.strftime("%Y-%m-%d", time.gmtime(time.time() - days * 86400))
        calls = [c for c in calls if c.get("ts", "")[:10] >= since]
    failed = [c for c in calls if c["is_error"]]
    kinds: dict[str, int] = {}
    for call in failed:
        kinds[call["error_kind"]] = kinds.get(call["error_kind"], 0) + 1
    out = {
        "total": {"sessions": len({(c["seat"], c["sid"]) for c in calls}), "calls": len(calls),
                  "failed": len(failed), "rate": round(100 * len(failed) / len(calls), 1) if calls else 0.0},
        "error_kinds": [{"error_kind": k, "failed": n} for k, n in sorted(kinds.items(), key=lambda kv: -kv[1])],
    }
    out.update({f"by_{d}": _table(calls, d) for d in DIMENSIONS})
    return out


def publish(rows: list[dict], roles: dict[str, str], own_scripts: set[str]) -> list[dict]:
    """A copy safe to paste in public: no machine, private project, private tool or private script name."""
    seats = {name: f"seat-{i}" + (f" ({roles[name]})" if roles.get(name) else "")
             for i, name in enumerate(sorted({r["seat"] for r in rows}), 1)}
    projects: dict[str, str] = {}
    out = []
    for row in rows:
        if row.get("kind") != "call":
            continue
        project = row.get("project", "")
        if project and project != "ymir":
            project = projects.setdefault(project, f"project-{len(projects) + 1}")
        model = row.get("model", "")
        out.append({**row, "seat": seats[row["seat"]], "project": project, "errand": "", "excerpt": "",
                    "tool": row["tool"] if row["tool"] in PUBLIC_TOOLS else "(other tool)",
                    "model": model.split("/")[-1],
                    "scripts": list(dict.fromkeys(s if s in own_scripts else "(other script)"
                                                  for s in row.get("scripts", [])))})
    return out


def markdown(report: dict, top: int = 12, minimum: int = 20) -> str:
    total = report["total"]
    lines = [f"**{total['calls']} executed tool calls in {total['sessions']} sessions — "
             f"{total['failed']} failed ({total['rate']}%).**", ""]
    for dimension in DIMENSIONS:
        rows = report[f"by_{dimension}"]
        if dimension == "script":  # the ones that fail most, among those run often enough to mean it
            rows = sorted((r for r in rows if r["calls"] >= minimum and r["script"] != "(other script)"),
                          key=lambda r: -r["rate"])
        rows = rows[-top:] if dimension == "day" else rows[:top]
        if not rows:
            continue
        lines += [f"### By {dimension}", "", f"| {dimension} | calls | failed | rate |", "|---|---:|---:|---:|"]
        lines += [f"| {r[dimension]} | {r['calls']} | {r['failed']} | {r['rate']}% |" for r in rows]
        lines.append("")
    lines += ["### Error kinds", "", "| kind | failed |", "|---|---:|"]
    lines += [f"| {r['error_kind']} | {r['failed']} |" for r in report["error_kinds"]]
    return "\n".join(lines) + "\n"
