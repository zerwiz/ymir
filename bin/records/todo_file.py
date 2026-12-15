#!/usr/bin/env python3
"""todo_file — the operator's to-do is one file, and this is the one door that writes it.

The to-do is `life/personal/me/todo.md` in the private home. It was cards on a board for a while; the board and its
card tools left (2026-12-11), so the door writes the file again (the board code is kept, unused, in
docs/reference/retired/todo-board/).

    todo.sh add "<what>" [--lane L] [--due YYYY-MM-DD] [--owner WHO] [--priority P]
                         [--source S] [--note TEXT] [--key K] [--label L]... [--json]
    todo.sh list [--lane L] [--json]
    todo.sh move <id|words> <lane>
    todo.sh remove <id|words>
    todo.sh flush                      # file what was queued for the retired board
    todo.sh status

Lanes are `Inbox · Today · This week · Waiting · Someday · Done`. Done is the tick; any other lane is a `lane …`
note on the item (or the heading it sits under). Every `- [ ]` / `- [x]` line is one item with a short id that
survives a tick. Writes are locked, written whole and renamed into place.

Exit: 0 done · 1 no such item, or the file could not be written · 2 usage.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from home_shelves import shelf, home as home_root  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]

LANES = ("Inbox", "Today", "This week", "Waiting", "Someday", "Done")
ADDED = "## Added in conversation"
_BOX = re.compile(r"^- \[( |x|X)\] (.*)$")
# the trail this door (and the voice) appends to an item; it is not part of the item, so not of its id
_STAMP = re.compile(r"\s*\*\([^()]*\b(?:ticked|reopened|updated|moved) by [^()]*\)\*")
_HALVES = (("His half", "his"), ("The derived half", "derived"), ("The house-kept half", "kept"))


def todo_path() -> Path:
    return shelf("life") / "personal" / "me" / "todo.md"


def queue_path() -> Path:
    return Path(os.environ.get("YMIR_STATE_DIR") or shelf("state")) / "todo-board-queue.jsonl"


def now() -> str:
    return _dt.datetime.now().strftime("%Y-%m-%d %H:%M")


@contextmanager
def locked():
    lock = queue_path().with_name("todo.lock")
    lock.parent.mkdir(parents=True, exist_ok=True)
    with open(lock, "a") as fh:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
        yield


def _half(heading: str) -> str:
    return next((name for prefix, name in _HALVES if heading.startswith(prefix)), "other")


def _lane(text: str, section: str, done: bool) -> str:
    if done:
        return "Done"
    said = re.findall(r"\blane (Inbox|Today|This week|Waiting|Someday)\b", text)
    if said:
        return said[-1]
    s = section.strip().lower()
    for prefix, lane in (("today", "Today"), ("this week", "This week"), ("waiting", "Waiting"), ("held", "Someday")):
        if s.startswith(prefix):
            return lane
    return "Inbox"


def items():
    """(lines, items): every checkbox line of the file, with its continuation lines."""
    path = todo_path()
    lines = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
    out, section, half = [], "", "other"
    for n, line in enumerate(lines):
        if line.startswith("# ") or line.startswith("## ") or line.startswith("### "):
            section = line.lstrip("# ").strip()
            if line.startswith("# "):
                half = _half(section)
            continue
        m = _BOX.match(line)
        if not m:
            continue
        text = m.group(2)
        k = n + 1
        while k < len(lines) and lines[k].startswith("      ") and not lines[k].lstrip().startswith("- ["):
            text += " " + lines[k].strip()
            k += 1
        plain = re.sub(r"[*`_]", "", text)
        due = re.search(r"\bdue (\d{4}-\d{2}-\d{2})\b", plain)
        done = m.group(1) in "xX"
        out.append({"id": "t" + hashlib.sha1(_STAMP.sub("", m.group(2)).encode()).hexdigest()[:5],
                    "line": n, "end": k - 1, "status": "done" if done else "open", "item": plain,
                    "section": section, "half": half, "lane": _lane(plain, section, done),
                    "due": due.group(1) if due else ""})
    return lines, out


def write(lines):
    # each write owns its temp file, so two writers never rename each other's away
    path = todo_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f"{path.name}.{os.getpid()}.{os.urandom(4).hex()}.tmp")
    try:
        tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
        tmp.replace(path)
    finally:
        try:
            tmp.unlink()
        except OSError:
            pass
    _ship(path)


def _ship(path: Path) -> None:
    """Commit the to-do through the home door so one dirty file never holds the clock (P-0167)."""
    home = home_root()
    if not (home / ".git").is_dir():
        return
    script = Path(os.environ.get("YMIR_HOME_SYNC") or (ROOT / "bin" / "vault" / "home-sync.sh"))
    if not script.is_file():
        return
    try:
        rel = path.resolve().relative_to(home.resolve()).as_posix()
    except ValueError:
        return
    env = {**os.environ, "YMIR_HOME": str(home)}
    try:
        done = subprocess.run(["bash", str(script), "ship", "todo: update the to-do", rel],
                              capture_output=True, text=True, env=env, timeout=120)
    except (OSError, subprocess.SubprocessError) as why:
        print(f"todo: written, not shipped — {why}", file=sys.stderr)
        return
    if done.returncode != 0:
        said = (done.stderr or done.stdout).strip().splitlines()[-1:] or ["home-sync refused"]
        print(f"todo: written, not shipped — {said[0]}", file=sys.stderr)


def find(needle: str):
    """By id, else by words; an open item is preferred over a ticked one."""
    needle = (needle or "").strip().lstrip("#").lower()
    lines, rows = items()
    if not needle:
        return lines, None
    rows = sorted(rows, key=lambda t: t["status"] != "open")
    hit = next((t for t in rows if t["id"] == needle), None)
    return lines, hit or next((t for t in rows if needle in t["item"].lower()), None)


def _clean(value) -> str:
    return " ".join(str(value or "").replace("(", "[").replace(")", "]").replace(";", ",").split())


def _insert(lines: list, block: list):
    """Newest first under 'Added in conversation'; the heading is made in his half when it is missing."""
    if ADDED in lines:
        at = lines.index(ADDED) + 1
        while at < len(lines) and not lines[at].strip():
            at += 1
        lines[at:at] = block
        return
    at = next((n for n, l in enumerate(lines) if l.startswith("## Held")), None)
    if at is None:
        at = next((n for n, l in enumerate(lines) if l.startswith("# The derived half")), len(lines))
    lines[at:at] = [ADDED, "", *block, ""]


def add(title: str, lane: str = "Inbox", due: str = "", owner: str = "", priority: str = "", source: str = "",
        note: str = "", key: str = "", labels=(), project: str = "") -> dict:
    """File one item. The same open words (or the same --key, ticked or not) are not filed twice."""
    title = " ".join(str(title or "").split())
    if not title:
        raise ValueError("an item needs words")
    lane = lane or "Inbox"
    if lane not in LANES:
        raise ValueError(f"no lane {lane!r}; the lanes are {', '.join(LANES)}")
    key = _clean(key)
    meta = [f"added {now()}"] + [f"{k} {_clean(v)}" for k, v in
                                 (("lane", "" if lane in ("Inbox", "Done") else lane), ("due", due),
                                  ("priority", priority), ("project", project), ("owner", owner),
                                  ("labels", ", ".join(labels or ())), ("source", source), ("key", key)) if v]
    entry = f"- [{'x' if lane == 'Done' else ' '}] **{title}** *({'; '.join(meta)})*"
    with locked():
        lines, rows = items()
        for t in rows:
            raw = lines[t["line"]]
            same_key = key and re.search(rf"\bkey {re.escape(key)}[;)]", raw)
            if same_key or (t["status"] == "open" and f"**{title}**" in raw):
                return {"verdict": "exists", "card": t["id"], "title": title}
        _insert(lines, [entry] + [f"      {l.strip()}" for l in str(note or "").splitlines() if l.strip()])
        write(lines)
        _, rows = items()
    card = next(t["id"] for t in rows if lines[t["line"]] == entry)
    return {"verdict": "filed", "card": card, "title": title, "lane": lane}


def move(needle: str, lane: str) -> dict | None:
    """Tick (Done) or untick and set the lane. None when no item matches."""
    if lane not in LANES:
        raise ValueError(f"no lane {lane!r}; the lanes are {', '.join(LANES)}")
    with locked():
        lines, t = find(needle)
        if not t:
            return None
        lines[t["line"]] = re.sub(r"^- \[( |x|X)\]", "- [x]" if lane == "Done" else "- [ ]", lines[t["line"]], count=1)
        said = "ticked by the to-do door" if lane == "Done" else (
            f"lane {lane}; " + ("reopened" if t["status"] == "done" else "moved") + " by the to-do door")
        lines[t["end"]] += f" *({said}, {now()})*"
        write(lines)
    return {"verdict": "moved", "card": t["id"], "lane": lane, "title": t["item"]}


def remove(needle: str) -> dict | None:
    with locked():
        lines, t = find(needle)
        if not t:
            return None
        del lines[t["line"]:t["end"] + 1]
        write(lines)
    return {"verdict": "removed", "card": t["id"], "title": t["item"]}


def cards(lane: str = "") -> list:
    rows = items()[1]
    return [{"card": t["id"], "title": t["item"], "state": t["lane"], "due": t["due"],
             "labels": [{"his": "his", "derived": "derived", "kept": "house-kept"}.get(t["half"], "inbox-other")],
             "description": t["item"]}
            for t in rows if not lane or t["lane"] == lane]


def flush() -> dict:
    """File the writes that were queued for the board and never reached him. A row that fails stays queued."""
    q = queue_path()
    if not q.is_file() or not q.stat().st_size:
        return {"verdict": "flushed", "sent": 0, "left": 0}
    with locked():                      # claim the queue, so two flushes never file a row twice
        if not q.is_file():
            return {"verdict": "flushed", "sent": 0, "left": 0}
        rows = q.read_text(encoding="utf-8").splitlines()
        q.unlink()
    sent, left = 0, []
    fields = ("lane", "due", "owner", "priority", "source", "note", "key", "labels")
    for raw in rows:
        try:
            item = json.loads(raw)["item"]
            add(item["title"], **{k: item[k] for k in fields if item.get(k)})
            sent += 1
        except (ValueError, KeyError, TypeError, OSError):
            left.append(raw)
    if left:
        with locked(), open(q, "a", encoding="utf-8") as fh:
            fh.write("".join(r + "\n" for r in left))
    return {"verdict": "flushed", "sent": sent, "left": len(left)}


def status() -> dict:
    q = queue_path()
    queued = len(q.read_text(encoding="utf-8").splitlines()) if q.is_file() else 0
    rows = items()[1]
    return {"road": "file", "ready": True, "file": "life/personal/me/todo.md",
            "open": sum(t["status"] == "open" for t in rows), "queued": queued}


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="todo.sh", description="the operator's to-do, one file behind one door")
    sub = p.add_subparsers(dest="verb")
    a = sub.add_parser("add")
    a.add_argument("title")
    a.add_argument("--lane", default="Inbox")
    for f in ("--due", "--owner", "--priority", "--note", "--key"):
        a.add_argument(f, default="")
    a.add_argument("--source", default="the command line")
    a.add_argument("--label", action="append", default=[])
    ls = sub.add_parser("list")
    ls.add_argument("--lane", default="")
    mv = sub.add_parser("move")
    mv.add_argument("card")
    mv.add_argument("lane")
    rm = sub.add_parser("remove")
    rm.add_argument("card")
    for s in (a, ls, mv, rm):
        s.add_argument("--json", action="store_true")
    sub.add_parser("flush")
    sub.add_parser("status")
    o = p.parse_args(argv)
    if not o.verb:
        p.print_help(sys.stderr)
        return 2
    lane = getattr(o, "lane", "")
    if lane and lane not in LANES:
        print(f"todo: no lane {lane!r}; the lanes are {', '.join(LANES)}", file=sys.stderr)
        return 2
    try:
        if o.verb == "status":
            print(json.dumps(status(), indent=2))
            return 0
        sent = flush()                  # anything still queued is filed before the verb runs
        if o.verb == "flush":
            print(json.dumps(sent))
            return 0
        if o.verb == "list":
            rows = cards(o.lane)
            if o.json:
                print(json.dumps({"cards": rows, "count": len(rows)}, ensure_ascii=False, indent=2))
            else:
                for c in rows:
                    print(f"#{c['card']:<7} {c['state']:<10} {c['due']:<10} {c['title'][:90]}")
                print(f"count: {len(rows)}")
            return 0
        if o.verb == "add":
            res = add(o.title, o.lane, o.due, o.owner, o.priority, o.source, o.note, o.key, o.label)
        else:
            res = move(o.card, o.lane) if o.verb == "move" else remove(o.card)
        if res is None:
            print(f"todo: no item matches {o.card!r}", file=sys.stderr)
            return 1
        if o.json:
            print(json.dumps(res, ensure_ascii=False, indent=2))
        else:
            print(f"todo: {res['verdict']} #{res['card']}" + (f" to {res['lane']}" if o.verb == "move" else "")
                  + f": {res['title'][:140]}")
        return 0
    except (OSError, ValueError) as exc:
        print(f"todo: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
