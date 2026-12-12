#!/usr/bin/env python3
"""loop-scan.py — repeated work, found in the house's past sessions and proposed as a room (plan 259 §15.8, §4.1).

It reads what the house already records, and nothing else:

    scripts   <home>/state/sessions/outbox/<seat>.ndjson   the session scanner's executed calls (plan 368, #1029):
              a script run BY HAND (no errand) in many sessions, on many days
    asks      <home>/state/sessions/index.db                the session index: the same ask, typed again on many days
    errands   <home>/state/eindri-reports/*.md               the errand reports: the same errand, sent again and again

Each repeated piece of work becomes a proposed room in the shape of plan 259 §4.1 (id, title, kind, prompt, writer,
schedule, seat), with its evidence: how many sessions or errands, on how many days, the first and the last, examples.
Work that is already a loop (named in config/cron.yaml, config/units.yaml, or a room or proposal in the home) is left
out, and so is anything matching a line of <home>/config/loop-scan.ignore (one word or name per line, # comments).

    loop-scan.py [read] [--json] [--fleet]      the proposals, one document per seat
    loop-scan.py accept <id> [--json]           file one proposal: through the plane's door when it has one; until
                                                then as <home>/bilskirnir/proposals/<id>/ (room.yaml, prompt.md,
                                                evidence.md), written through bin/vault/home-sync.sh begin → ship

Lines (environment): LOOP_SCAN_MIN_SESSIONS=5, LOOP_SCAN_MIN_DAYS=5, LOOP_SCAN_DAYS=30 (the window read).
Exit: read — 0 · accept — 0 filed, 1 failed, 3 refused (not found, or already a room or a proposal) · 2 usage.
Test seams (with scanlib's): LOOP_SCAN_HOME_SYNC (the home-sync command), LOOP_SCAN_TZ (an IANA zone name).
"""
# card:
#   id: loop-scan
#   does: find work done by hand again and again in past sessions and errands, and propose each as a scheduled room
#   when: what do I keep doing by hand; which work should become a loop; propose a room from repeated work
#   run: bin/records/loop-scan.py read --json
#   effect: read, write
#   test: bin/records/tests/test_loop_scan.sh
#   reason: the session scanner counts failures and the errand reports are read one at a time; nothing looked for the same work repeated
# end card
from __future__ import annotations

import json
import os
import re
import sqlite3
import sys
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "ward"))
import scanlib as S  # noqa: E402

VERSION = "1.0.0"
MIN_SESSIONS = int(os.environ.get("LOOP_SCAN_MIN_SESSIONS") or 5)
MIN_DAYS = int(os.environ.get("LOOP_SCAN_MIN_DAYS") or 5)
WINDOW_DAYS = float(os.environ.get("LOOP_SCAN_DAYS") or 30)
# The house's own plumbing is run by law in every session (bearings, replies, the home's door, the finders, the desk
# check before a restart, dispatch); it is how work is done, not work to schedule. The gates and the tests are part of
# building and already run on every push. Only a house door (a script under bin/) can become a command room; a
# helper of another repository is that repository's business. A seat adds its own names in loop-scan.ignore.
PLUMBING = {"saga-session-start.sh", "reply.sh", "eindri-send.sh", "eindri-start.sh", "eindri-acclaim.sh",
            "home-sync.sh", "skill-find.sh", "where.sh", "rodd-arm.sh", "fleet-tell.sh", "tell.sh", "veil.sh",
            "handoff-packet.py", "catalog.sh", "hodd.sh", "arm-send.sh", "agent-run.sh", "ymir", "in-call.sh",
            "einherjar-spawn.sh", "eindri-answer.sh", "hoard-lib.sh", "hodd-set.sh", "plan.sh", "install.sh"}
STOP = {"the", "a", "an", "and", "or", "of", "to", "in", "on", "for", "with", "is", "it", "this", "that", "from",
        "by", "at", "be", "as", "all", "every", "please", "now", "then", "we", "i", "you", "my", "our", "pr"}
DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]


def zone() -> tuple[str, object]:
    """(IANA name, tzinfo) of this seat: the schedule is written in the seat's own time. "" when it is not known."""
    name = os.environ.get("LOOP_SCAN_TZ") or os.environ.get("TZ") or ""
    if not name:
        try:
            name = os.path.realpath("/etc/localtime").split("zoneinfo/", 1)[1]
        except (IndexError, OSError):
            name = ""
    try:
        from zoneinfo import ZoneInfo

        return (name, ZoneInfo(name)) if name else ("", timezone.utc)
    except Exception:  # noqa: BLE001 — an unknown zone is UTC, and the proposal says so (timezone_default)
        return "", timezone.utc


def slug(text: str, n: int = 5) -> str:
    words = [w for w in re.sub(r"[^a-z0-9]+", " ", text.lower()).split() if w not in STOP and not w.isdigit()]
    return "-".join(words[:n])


def ignored(home: Path | None) -> list[str]:
    path = home / "config" / "loop-scan.ignore" if home else None
    try:
        lines = path.read_text(encoding="utf-8").splitlines() if path else []
    except OSError:
        lines = []
    return [ln.strip().lower() for ln in lines if ln.strip() and not ln.strip().startswith("#")]


def scheduled(home: Path | None) -> str:
    """Everything already a loop, as one lower-cased text to search: the schedule, the units, rooms and proposals."""
    parts = []
    files = [S.ROOT / "config" / "units.yaml"]
    if home:
        files += [home / "config" / "cron.yaml", *home.glob("bilskirnir/rooms/*/room.yaml"),
                  *home.glob("bilskirnir/proposals/*/room.yaml")]
    for f in files:
        try:
            parts.append(f.read_text(encoding="utf-8", errors="replace"))
        except OSError:
            continue
    return "\n".join(parts).lower()


def schedule(stamps: list[float]) -> dict:
    """A schedule read from when the work was done: weekdays, one weekday, or every day, at the hour it is most done."""
    name, tz = zone()
    local = sorted(datetime.fromtimestamp(t, tz) for t in stamps)
    firsts: dict[str, datetime] = {}
    for d in local:
        firsts.setdefault(d.strftime("%Y-%m-%d"), d)
    hours = [d.hour for d in local]
    hour = max(set(hours), key=hours.count) if hours else 9
    weekdays = {d.isoweekday() % 7 for d in firsts.values()}
    span = (local[-1] - local[0]).days if local else 0
    if len(weekdays) == 1 and span >= 14:
        day = weekdays.pop()
        cron, words = f"0 {hour} * * {day}", f"every {DAYS[day]} at {hour:02d}:00"
    elif weekdays and weekdays <= {1, 2, 3, 4, 5}:
        cron, words = f"0 {hour} * * 1-5", f"weekdays at {hour:02d}:00"
    else:
        cron, words = f"0 {hour} * * *", f"every day at {hour:02d}:00"
    return {"cron": cron, "timezone": name or "UTC", "timezone_default": not name, "words": words}


def evidence(kind: str, stamps: list[float], examples: list[str], sessions: int) -> dict:
    days = sorted({time.strftime("%Y-%m-%d", time.gmtime(t)) for t in stamps})
    return {"kind": kind, "count": len(stamps), "sessions": sessions, "days": len(days),
            "first": S.iso(min(stamps)), "last": S.iso(max(stamps)), "examples": examples[:5]}


def room(rid: str, title: str, kind: str, prompt: str, stamps: list[float], ev: dict, command: str = "") -> dict:
    return {"id": rid, "title": title, "kind": kind, "prompt": prompt, "command": command,
            "writer": f"{rid} (proposed: name the record it writes; one record, one writer)",
            "schedule": schedule(stamps), "seat": {"machine": S.seat(), "lanes": []},
            "fresh_within": "", "evidence": ev}


def script_path(name: str) -> str:
    """The house door of this name under bin/, or "" when the house has none (a helper of another repository)."""
    hits = sorted(str(p.relative_to(S.ROOT)) for p in (S.ROOT / "bin").rglob(name) if p.is_file())
    # A name the gates own anywhere (a vendored kit copies them) is a gate, whichever copy sorts first.
    return next((h for h in hits if building(h)), hits[0] if hits else "")


def building(path: str) -> bool:
    """A gate, a ward of the push, or a test: it runs on every push already."""
    return "/gates/" in "/" + path or "/tests/" in path


def from_scripts(home: Path | None, skip: list[str], done: str, since: float) -> tuple[dict, list[dict]]:
    road = "ymir sessions collect → <home>/state/sessions/outbox"
    outbox = Path(os.environ.get("YMIR_STATE_DIR") or (home / "state" if home else Path("/nonexistent"))) / "sessions" / "outbox"
    files = sorted(outbox.glob("*.ndjson")) if outbox.is_dir() else []
    if not files:
        return S.source("scripts", "not-set", road, "the session scanner has not collected on this seat: ymir sessions collect"), []
    runs: dict[str, list[tuple[float, str]]] = defaultdict(list)
    newest = 0.0
    for f in files:
        newest = max(newest, f.stat().st_mtime)
        with f.open(encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if '"scripts"' not in line:
                    continue
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                if r.get("kind") != "call" or r.get("errand") or not r.get("scripts"):
                    continue
                try:
                    ts = datetime.fromisoformat(str(r.get("ts", "")).replace("Z", "+00:00")).timestamp()
                except ValueError:
                    continue
                if ts < since:
                    continue
                for name in r["scripts"]:
                    runs[name].append((ts, f"{r.get('harness', '')}:{r.get('sid', '')}"))
    out = []
    for name, seen in runs.items():
        low = name.lower()
        if (name in PLUMBING or low.startswith("test_") or "-test." in low or ".test." in low
                or any(w in low for w in skip) or low in done):
            continue
        sessions = {sid for _, sid in seen}
        stamps = [t for t, _ in seen]
        days = {time.strftime("%Y-%m-%d", time.gmtime(t)) for t in stamps}
        if len(sessions) < MIN_SESSIONS or len(days) < MIN_DAYS:
            continue
        path = script_path(name)
        if not path or building(path):
            continue
        rid = "loop-" + slug(name.rsplit(".", 1)[0], 6)
        prompt = (f"Run `{path}` on {S.seat()} on its schedule. Report only when it fails or its answer changes; "
                  f"otherwise close the thread quietly. (The scanner records which script ran, not its arguments: "
                  f"name them before this room is sealed.)")
        out.append(room(rid, f"Run {name} on a schedule", "command", prompt, stamps,
                        evidence("script", stamps, sorted(sessions)[-5:], len(sessions)), command=path))
    return S.source("scripts", "cached", road, f"{len(files)} outbox file(s)", S.now() - newest), out


def from_asks(home: Path | None, skip: list[str], done: str, since: float) -> tuple[dict, list[dict]]:
    road = "ymir sessions scan → <home>/state/sessions/index.db"
    db = Path(os.environ.get("YMIR_STATE_DIR") or (home / "state" if home else Path("/nonexistent"))) / "sessions" / "index.db"
    if not db.is_file():
        return S.source("asks", "not-set", road, "the session index is empty on this seat: ymir sessions scan"), []
    try:
        c = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
        rows = c.execute("SELECT id, title, started FROM sessions WHERE confidential=0 AND title!='' AND started>=?",
                         (since,)).fetchall()
        c.close()
    except sqlite3.Error as exc:
        return S.source("asks", "down", road, f"the session index could not be read: {exc}"), []
    groups: dict[str, list[tuple[float, str, str]]] = defaultdict(list)
    for sid, title, started in rows:
        if title.lower().startswith("subagent:") or any(w in title.lower() for w in skip):
            continue
        key = slug(title, 4)
        if len(key.split("-")) >= 2:
            groups[key].append((float(started or 0), sid, title))
    out = []
    for key, seen in groups.items():
        stamps = [t for t, _, _ in seen]
        days = {time.strftime("%Y-%m-%d", time.gmtime(t)) for t in stamps}
        if len(seen) < MIN_SESSIONS or len(days) < MIN_DAYS or key in done:
            continue
        newest = max(seen)[2]
        out.append(room("ask-" + key, newest[:80], "agent",
                        f"{newest}\n\n(This ask was typed by hand in {len(seen)} sessions on {len(days)} days; "
                        f"write the room's full prompt from the newest one before it is sealed.)",
                        stamps, evidence("ask", stamps, [t for _, _, t in sorted(seen)[-5:]], len(seen))))
    return S.source("asks", "cached", road, f"{len(rows)} session(s) in the window", S.now() - db.stat().st_mtime), out


def from_errands(home: Path | None, skip: list[str], done: str, since: float) -> tuple[dict, list[dict]]:
    road = "<home>/state/eindri-reports"
    reports = home / "state" / "eindri-reports" if home else None
    if not reports or not reports.is_dir():
        return S.source("errands", "not-set", road, "no errand report has been written on this seat"), []
    groups: dict[str, list[tuple[float, str, str]]] = defaultdict(list)
    newest = 0.0
    for f in reports.glob("*.md"):
        m = f.stat().st_mtime
        newest = max(newest, m)
        if m < since:
            continue
        try:
            head = f.read_text(encoding="utf-8", errors="replace").split("\n", 1)[0]
        except OSError:
            continue
        title = head.lstrip("# ").split(" — ", 1)[-1].strip() if head.startswith("#") else f.stem
        if any(w in (title + " " + f.stem).lower() for w in skip):
            continue
        key = slug(title, 4)
        # A title that shares no word with its errand's name was written by a script about the errand (a closing
        # notice), not by whoever sent it: it says nothing about the work, so it is not grouped.
        if len(key.split("-")) >= 2 and set(key.split("-")) & set(f.stem.lower().split("-")):
            groups[key].append((m, f.stem, title))
    out = []
    for key, seen in groups.items():
        stamps = [t for t, _, _ in seen]
        days = {time.strftime("%Y-%m-%d", time.gmtime(t)) for t in stamps}
        if len(seen) < MIN_SESSIONS or len(days) < MIN_DAYS or key in done:
            continue
        title = max(seen)[2]
        out.append(room("errand-" + key, title[:80], "agent",
                        f"{title}\n\n(This errand was sent {len(seen)} times on {len(days)} days; its newest "
                        f"report is state/eindri-reports/{max(seen)[1]}.md. Write the room's prompt from its brief "
                        f"before it is sealed.)",
                        stamps, evidence("errand", stamps, [s for _, s, _ in sorted(seen)[-5:]], len(seen))))
    return S.source("errands", "cached", road, "", S.now() - newest if newest else None), out


def read_scan() -> dict:
    home = S.home()
    skip, done = ignored(home), scheduled(home)
    since = S.now() - WINDOW_DAYS * 86400
    sources, proposals = [], []
    for reader in (from_scripts, from_asks, from_errands):
        src, rows = reader(home, skip, done, since)
        sources.append(src)
        proposals.extend(rows)
    taken: set[str] = set()
    for p in sorted(proposals, key=lambda p: (-p["evidence"]["days"], -p["evidence"]["count"])):
        base, n = p["id"], 2
        while p["id"] in taken:
            p["id"], n = f"{base}-{n}", n + 1
        taken.add(p["id"])
    proposals.sort(key=lambda p: (-p["evidence"]["days"], -p["evidence"]["count"]))
    return S.document("loops", sources, [], proposals=proposals, version=VERSION,
                      lines={"min_sessions": MIN_SESSIONS, "min_days": MIN_DAYS, "window_days": WINDOW_DAYS})


def yaml_scalar(v) -> str:
    return json.dumps(v, ensure_ascii=False) if isinstance(v, str) else str(v)


def write_proposal(home: Path, p: dict) -> list[Path]:
    d = home / "bilskirnir" / "proposals" / p["id"]
    d.mkdir(parents=True, exist_ok=True)
    s, seat = p["schedule"], p["seat"]
    room_yaml = "\n".join([
        f"# A proposed room (plan 259 §4.1), filed by bin/records/loop-scan.py on {S.iso(S.now())}.",
        "# It is not a room yet: name its writer and its record, then move it to bilskirnir/rooms/ (or file it in the plane).",
        f"id: {p['id']}", f"title: {yaml_scalar(p['title'])}", f"kind: {p['kind']}",
        f"schedule: {{ cron: {yaml_scalar(s['cron'])}, timezone: {yaml_scalar(s['timezone'])} }}   # {s['words']}"
        + ("; UTC is the default: this seat's time zone was not found" if s.get("timezone_default") else ""),
        "prompt: prompt.md", *( [f"command: {yaml_scalar(p['command'])}"] if p.get("command") else [] ),
        f"writer: {yaml_scalar(p['writer'])}", "seat:", f"  machine: {yaml_scalar(seat['machine'])}",
        "  lanes: []                 # chosen by the lane law (plan 259 §6.2) when the room is sealed",
        "status: proposed", "evidence: evidence.md", ""])
    ev = p["evidence"]
    evidence_md = "\n".join([
        f"# Evidence for {p['id']}", "",
        f"- kind: {ev['kind']}", f"- seen: {ev['count']} times, in {ev['sessions']} sessions or errands, on {ev['days']} days",
        f"- first: {ev['first']}", f"- last: {ev['last']}", "", "## Examples", "",
        *[f"- {e}" for e in ev["examples"]], "", "## CHANGE LOG", "",
        f"- {S.iso(S.now())[:10]} — filed by bin/records/loop-scan.py accept.", ""])
    files = {d / "room.yaml": room_yaml, d / "prompt.md": p["prompt"].rstrip() + "\n", d / "evidence.md": evidence_md}
    for path, text in files.items():
        path.write_text(text, encoding="utf-8")
    return list(files)


def accept(rid: str) -> tuple[int, dict]:
    home = S.home()
    if home is None:
        return 1, {"ok": False, "error": "no home is set (YMIR_HOME); there is nowhere to file the proposal"}
    found = next((p for p in read_scan()["proposals"] if p["id"] == rid), None)
    if found is None:
        return 3, {"ok": False, "error": f"no proposal {rid} in the scan on this seat (it may have been filed already)"}
    for where in ("rooms", "proposals"):
        if (home / "bilskirnir" / where / rid).exists():
            return 3, {"ok": False, "error": f"bilskirnir/{where}/{rid} already exists"}
    # The plane (zerwiz/ymir-plane) has no door to file a room yet (plan 259 §8; its API contract names none), so the
    # proposal is filed in the home, where the plane's loader reads rooms from (§4).
    sync = (os.environ.get("LOOP_SCAN_HOME_SYNC") or f"bash {S.ROOT / 'bin' / 'vault' / 'home-sync.sh'}").split()
    rc, _ = S.run([*sync, "begin"], timeout=120)
    if rc not in (0,):
        return 1, {"ok": False, "error": f"home-sync.sh begin refused (exit {rc}); nothing was written"}
    paths = write_proposal(home, found)
    rel = [str(p.relative_to(home)) for p in paths]
    rc, out = S.run([*sync, "ship", f"bilskirnir: propose room {rid} (loop-scan)", *rel], timeout=180)
    if rc != 0:
        return 1, {"ok": False, "error": f"home-sync.sh ship failed (exit {rc}); the files are written but not shipped",
                   "paths": rel}
    return 0, {"ok": True, "id": rid, "filed": "home", "paths": rel,
               "plane": "the plane has no door to file a room yet; the proposal waits in the home"}


def main(argv: list[str]) -> int:
    if any(a in ("-h", "--help") for a in argv):
        print(__doc__)
        return 0
    if "--version" in argv:
        print(VERSION)
        return 0
    as_json = "--json" in argv
    args = [a for a in argv if a != "--json"]
    if args and args[0] == "accept":
        if len(args) != 2 or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,80}", args[1]):
            print("error: accept needs one proposal id\nhelp: loop-scan.py accept <id> [--json]", file=sys.stderr)
            return 2
        rc, doc = accept(args[1])
        print(json.dumps(doc, ensure_ascii=False) if as_json else (doc.get("error") or f"filed: {', '.join(doc['paths'])}"))
        return rc
    rest = [a for a in args if a != "read"]
    if any(a != "--fleet" for a in rest):
        print("error: unknown argument\nhelp: loop-scan.py [read] [--json] [--fleet] | accept <id>", file=sys.stderr)
        return 2
    doc = read_scan()
    if "--fleet" in rest:
        doc["fleet"] = S.fleet("bin/records/loop-scan.py", ["read", "--json"])
    if as_json:
        print(json.dumps(doc, ensure_ascii=False))
        return 0
    print(f"loops · {doc['seat']} · {doc['measured_at']}")
    for s in doc["sources"]:
        print(f"  source {s['id']}: {s['state']}{' — ' + s['why'] if s['why'] else ''}")
    for p in doc["proposals"]:
        ev = p["evidence"]
        print(f"  {p['id']}: {p['title']} — {p['schedule']['words']} · {ev['count']}× in {ev['sessions']} on {ev['days']} days")
    if not doc["proposals"]:
        print("  no repeated work found in the sources that answered")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
