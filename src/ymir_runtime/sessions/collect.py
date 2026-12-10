"""`collect` — read what is new on this machine and append it to one NDJSON file for this seat.

Incremental twice over: a file whose last complete line has not moved since the last run is not opened,
and an event already written (session id, event id) is never written again.

Only **executed** tool calls are recorded: a call counts when its result is in the log.
"""

from __future__ import annotations

import json
import os
import re
import sqlite3
import time
from pathlib import Path
from typing import Mapping

from . import reader, shell
from .common import environment, in_vault, redact, seat_name, state_dir, user_home

TOOL_NAMES = {"Bash": "bash", "exec_command": "bash", "shell": "bash", "Read": "read", "Edit": "edit",
              "Write": "write", "Grep": "grep", "Glob": "glob"}
# A result the harness wrote for a call that never ran.
NEVER_RAN = re.compile(r"user doesn't want to proceed|tool use was rejected|Request interrupted by user", re.I)
KINDS = (
    ("timeout", r"timed? ?out|exit(?:ed with)? code:? 124\b"),
    ("no_such_file", r"no such file or directory|ENOENT|file (?:does not|doesn't) exist|path (?:not found|does not exist)"),
    ("command_not_found", r"command not found|not recognized as"),
    ("edit_mismatch", r"string to replace not found|could not find the exact text|old_string|found \d+ (?:matches|occurrences)|has not been read yet|modified since"),
    ("permission_denied", r"permission denied|EACCES|operation not permitted"),
    ("syntax_error", r"syntax error|SyntaxError|unexpected token"),
    ("refused", r"\brefused\b|blocked by|\bdenied\b|not allowed|hook error"),
    ("network", r"could not resolve|connection (?:reset|refused)|network is unreachable|ECONNREFUSED|ETIMEDOUT"),
    ("traceback", r"Traceback \(most recent call last\)"),
    ("test_failure", r"\bFAIL(?:ED)?\b|assertion(?:Error)?"),
)


def error_kind(text: str) -> str:
    # "Connection refused" is the network's word, not a guard's.
    if re.search(r"connection refused|ECONNREFUSED", text or "", re.I):
        return "network"
    return next((name for name, pattern in KINDS if re.search(pattern, text or "", re.I)), "unclassified")


def roots(env: Mapping[str, str]) -> dict[str, Path]:
    home = user_home(env)
    return {"pi": home / ".pi/agent/sessions", "claude": home / ".claude/projects", "codex": home / ".codex/sessions"}


def outbox(env: Mapping[str, str] | None = None) -> Path:
    env = environment(env)
    return state_dir(env) / "outbox" / f"{seat_name(env)}.ndjson"


def open_state(env: Mapping[str, str]) -> sqlite3.Connection:
    state_dir(env).mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(state_dir(env) / "collect.db", timeout=60)
    db.executescript("""CREATE TABLE IF NOT EXISTS files(path TEXT PRIMARY KEY, off INTEGER);
        CREATE TABLE IF NOT EXISTS seen(sid TEXT, event_id TEXT, PRIMARY KEY(sid, event_id));
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value INTEGER);""")
    return db


def complete_end(path: Path, size: int) -> int:
    """The offset just past the last newline: a half-written line waits for the next run."""
    with path.open("rb") as handle:
        end = size
        while end > 0:
            start = max(0, end - 65536)
            handle.seek(start)
            found = handle.read(end - start).rfind(b"\n")
            if found >= 0:
                return start + found + 1
            end = start
    return 0


def project_of(cwd: str, env: Mapping[str, str]) -> tuple[str, str]:
    """(project, errand). A worktree under `.yggdrasil/` belongs to its repository."""
    if not cwd:
        return "", ""
    if "/.yggdrasil/" in cwd:
        repo, rest = cwd.split("/.yggdrasil/", 1)
        return os.path.basename(repo), rest.split("/")[0]
    path, home = Path(cwd), user_home(env)
    if path == home:
        return "home", ""
    for candidate in (path, *path.parents):
        if candidate == home:
            break
        if (candidate / ".git").exists():
            return candidate.name, ""
    return path.name, ""


def records(harness: str, path: Path, events: list[dict], env: Mapping[str, str], db: sqlite3.Connection):
    """(the new records of one file, whether it is confidential)."""
    start = next((e for e in events if e["type"] == "session_start"), None)
    if start is None:
        return [], False
    if in_vault(start.get("cwd", ""), env):
        return [], True
    sid = start.get("id") or path.stem
    seat = seat_name(env)
    project, errand = project_of(start.get("cwd", ""), env)
    asked: dict[str, tuple[dict, str]] = {}
    out: list[dict] = []
    model = start.get("model") or ""
    for event in events:
        if event["type"] == "assistant_message":
            model = event.get("model") or model
            asked.update({c["id"]: (c, event.get("model") or model) for c in event["toolCalls"]})
            continue
        if event["type"] != "tool_result":
            continue
        text = event.get("content") or ""
        if event["isError"] and NEVER_RAN.search(text[:300]):
            continue
        request, used = asked.get(event.get("toolCallId"), ({}, model))
        event_id = str(event.get("id") or event.get("toolCallId"))
        if not db.execute("INSERT OR IGNORE INTO seen VALUES(?,?)", (sid, event_id)).rowcount:
            continue
        # The call's own name wins when the driver renamed it (a Codex `exec` that ran a shell).
        name = "shell" if request.get("name") == "shell" else event.get("toolName") or request.get("name") or "unknown"
        tool = TOOL_NAMES.get(name, name)
        command = request.get("command")
        failed = bool(event["isError"])
        out.append({
            "kind": "call", "seat": seat, "sid": sid, "event_id": event_id, "ts": event.get("timestamp") or "",
            "harness": harness, "project": project, "errand": errand, "tool": tool,
            "scripts": shell.executed_scripts(command) if tool == "bash" and isinstance(command, str) else [],
            "model": used, "is_error": failed, "exit_code": event.get("exitCode"),
            "error_kind": error_kind(text) if failed else "", "excerpt": redact(text, env) if failed else "",
        })
    if out:
        stamps = sorted(r["ts"] for r in out if r["ts"])
        out.insert(0, {"kind": "session", "seat": seat, "sid": sid, "harness": harness, "project": project,
                       "errand": errand, "model": model, "started": start.get("timestamp") or "",
                       "last": stamps[-1] if stamps else ""})
    return out, False


def collect(env: Mapping[str, str] | None = None, since_days: float | None = 30) -> dict:
    """`since_days` limits only the FIRST read of a file; None reads all history."""
    env = environment(env)
    db = open_state(env)
    cutoff = time.time() - since_days * 86400 if since_days is not None else 0
    todo: dict[Path, tuple[str, int]] = {}
    for harness, root in roots(env).items():
        for path in sorted(root.rglob("*.jsonl")) if root.is_dir() else []:
            try:
                stat = path.stat()
                row = db.execute("SELECT off FROM files WHERE path=?", (str(path),)).fetchone()
                if row is None and stat.st_mtime < cutoff:
                    continue
                end = complete_end(path, stat.st_size)
            except OSError:
                continue
            if end and (row is None or end != row[0]):
                todo[path] = (harness, end)
    result = {"seat": seat_name(env), "files_read": 0, "new_calls": 0, "new_failures": 0, "confidential": 0,
              "unreadable": 0, "not_sessions": 0}
    target = outbox(env)
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("a", encoding="utf-8") as sink:
        os.chmod(target, 0o600)
        for path, events, error in reader.read(list(todo), env):
            harness, end = todo[path]
            rows, confidential = records(harness, path, events, env, db)
            sink.write("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))
            sink.flush()
            foreign = error.startswith("unknown session format")  # e.g. a harness's own journal
            result["not_sessions"] += foreign
            if error and not foreign:
                result["unreadable"] += 1  # the offset stays, so the next run tries again
            else:
                db.execute("INSERT OR REPLACE INTO files VALUES(?,?)", (str(path), end))
            db.commit()
            result["files_read"] += 1
            result["confidential"] += confidential
            calls = [r for r in rows if r["kind"] == "call"]
            result["new_calls"] += len(calls)
            result["new_failures"] += sum(r["is_error"] for r in calls)
    db.close()
    return result
