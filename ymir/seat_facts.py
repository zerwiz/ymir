"""What ONE seat can say about itself, printed as JSON. Reads; changes nothing.

The registry (ymir/registry.py) runs this file on every machine: locally, or fed on stdin over ssh
(`ssh <seat> python3 -I - <arg>`). So it is stdlib only, imports nothing from `ymir`, and runs on
the Python a seat already has, before that seat is updated. For the same reason it finds the home
itself, in the resolver's order: $YMIR_HOME → ~/.config/ymir/home → the documented default.

The one argument is base64 JSON: {"repo_paths": [clone paths the project registry names for any seat]}.
A thing that cannot be read is `null`, never an empty list: "no agents" and "could not ask" differ.
"""
from __future__ import annotations

import base64
import json
import os
import platform
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

HOME = Path.home()
USER_BINS = (".local/bin", ".pi/agent/bin", ".bun/bin", ".local/share/mise/shims", ".npm-global/bin", ".cargo/bin")
CLONE_ROOTS = ("", "CodeP", "Code")
META_FIELDS = ("id", "harness", "model", "window", "worktree", "project", "sender", "launch_iso", "seat_state",
               "role", "kind", "backend")


def run(argv: list[str], timeout: float = 15) -> str | None:
    try:
        done = subprocess.run(argv, capture_output=True, text=True, errors="replace", timeout=timeout,
                              stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return done.stdout if done.returncode == 0 else None


def read(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def ymir_home() -> Path:
    value = os.environ.get("YMIR_HOME") or read(HOME / ".config" / "ymir" / "home").split("\n", 1)[0].strip()
    if value:
        return Path(os.path.expanduser(value))
    return HOME / ("ymirhome" if platform.system() == "Darwin" else "Documents/ymirhome")


def state_dir(home: Path) -> Path:
    value = os.environ.get("BROKK_STATE_OVERRIDE") or os.environ.get("YMIR_STATE_DIR")
    return Path(value) if value else home / "state"


def errands(state: Path) -> list[dict] | None:
    if not state.is_dir():
        return None
    rows = []
    for meta in sorted(state.glob("*.meta")):
        fields = dict(line.split("=", 1) for line in read(meta).splitlines() if "=" in line)
        row = {key: fields.get(key, "") for key in META_FIELDS}
        row["id"] = row["id"] or meta.stem
        status = [line for line in read(state / f"{meta.stem}.status").splitlines() if line.strip()]
        row["status"] = status[-1][:200] if status else ""
        row["done_mark"] = (state / f"{meta.stem}.done").exists()
        rows.append(row)
    return rows


def agents() -> list[dict] | None:
    herdr = shutil.which("herdr")
    out = run([herdr, "agent", "list"]) if herdr else None
    if out is None:
        return None
    try:
        listed = json.loads(out)["result"]["agents"]
    except (ValueError, KeyError, TypeError):
        return None
    return [{"pane": a.get("pane_id", ""), "agent": a.get("agent", ""), "status": a.get("agent_status", ""),
             "cwd": a.get("cwd", ""), "name": a.get("name", ""), "title": a.get("terminal_title_stripped", "")}
            for a in listed]


def listening() -> list[int] | None:
    ports: set[int] = set()
    found = False
    for table in ("/proc/net/tcp", "/proc/net/tcp6"):
        lines = read(Path(table)).splitlines()[1:]
        found = found or bool(lines)
        for line in lines:
            cells = line.split()
            if len(cells) > 3 and cells[3] == "0A":  # LISTEN
                ports.add(int(cells[1].rsplit(":", 1)[1], 16))
    return sorted(ports) if found else None


def tunnel_configs() -> list[str] | None:
    """The config files the running cloudflared processes were started with (basenames)."""
    out = run(["ps", "-eo", "args="])
    if out is None:
        return None
    names = set()
    for line in out.splitlines():
        words = line.split()
        if not words or "cloudflared" not in os.path.basename(words[0]):
            continue
        for i, word in enumerate(words):
            if word == "--config" and i + 1 < len(words):
                names.add(os.path.basename(words[i + 1]))
            elif word.startswith("--config="):
                names.add(os.path.basename(word.split("=", 1)[1]))
    return sorted(names)


def switched_off() -> list[str]:
    """The desk's switch marks (plan 404): one file per service the operator turned off."""
    where = Path(os.environ.get("GIMLE_SWITCH_DIR") or HOME / ".local/state/gimle/switched-off")
    try:
        return sorted(os.listdir(where))
    except OSError:
        return []


def clone(path: Path) -> dict | None:
    if not (path / ".git").exists():
        return None
    git = ["git", "-C", str(path)]
    origin = (run([*git, "config", "--get", "remote.origin.url"]) or "").strip()
    if "@" in origin and "://" in origin:  # never carry a credential out of a remote URL
        scheme, rest = origin.split("://", 1)
        origin = f"{scheme}://{rest.split('@', 1)[1]}"
    trees = run([*git, "worktree", "list", "--porcelain"]) or ""
    return {"path": str(path), "origin": origin,
            "branch": (run([*git, "rev-parse", "--abbrev-ref", "HEAD"]) or "").strip(),
            "worktrees": max(0, sum(line.startswith("worktree ") for line in trees.splitlines()) - 1)}


def clones(named: list[str]) -> list[dict]:
    """Every clone the registry names that is here, and every clone in the usual folders."""
    seen: dict[str, dict] = {}
    candidates = [Path(os.path.expanduser(p)) for p in named]
    for root in CLONE_ROOTS:
        base = HOME / root
        try:
            candidates += [d for d in sorted(base.iterdir()) if d.is_dir() and not d.name.startswith(".")
                           and not d.is_symlink()]
        except OSError:
            continue
    for path in candidates:
        if str(path) not in seen:
            found = clone(path)
            if found:
                seen[str(path)] = found
    return list(seen.values())


def capability(state: Path) -> list[dict]:
    rows = []
    for record in sorted((state / "fleet" / "capability").glob("*.json")):
        try:
            data = json.loads(read(record))
        except ValueError:
            continue
        if isinstance(data, dict) and data.get("host"):
            rows.append(data)
    return rows


def pin() -> str:
    tree = HOME / "ymir-runtime"
    return (run(["git", "-C", str(tree), "rev-parse", "--short=9", "HEAD"]) or "").strip() if tree.exists() else ""


def collect(args: dict) -> dict:
    os.environ["PATH"] = os.pathsep.join([os.environ.get("PATH", "")] + [str(HOME / d) for d in USER_BINS])
    state = state_dir(ymir_home())
    return {"hostname": socket.gethostname().split(".")[0].lower(), "at": int(time.time()), "pin": pin(),
            "errands": errands(state), "agents": agents(), "listening": listening(),
            "tunnels": tunnel_configs(), "switched_off": switched_off(),
            "clones": clones(list(args.get("repo_paths") or [])), "capability": capability(state)}


if __name__ == "__main__":
    given = json.loads(base64.b64decode(sys.argv[1])) if len(sys.argv) > 1 else {}
    print(json.dumps(collect(given)))
