#!/usr/bin/env python3
"""The body of meetings.sh. Run it through that door, which sets the engine, the home and the root."""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(os.environ["SNOTRA_ROOT"])
HOME = pathlib.Path(os.environ["YMIR_HOME"])
MEETINGS = pathlib.Path(os.environ["MEETINGS_DIR"])
URL = os.environ.get("VEXA_API_URL", "").rstrip("/")
KEY = os.environ.get("VEXA_API_KEY", "")
STORE = ROOT / "systems/snotra/services/record/snotra-store.sh"
BOT = ROOT / "systems/snotra/services/ear/snotra-bot.sh"
ENDED = ("completed", "failed")


class Refused(Exception):
    pass


def engine_get(path: str) -> dict:
    if not URL or not KEY:
        raise Refused("no meeting engine is set up on this machine")
    req = urllib.request.Request(URL + path, headers={"X-API-Key": KEY})
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.load(r)
    except urllib.error.HTTPError as exc:
        raise Refused(f"the meeting engine answered HTTP {exc.code}") from None
    except (OSError, ValueError) as exc:
        raise Refused(f"the meeting engine does not answer ({exc.__class__.__name__})") from None


def run(*argv: str) -> str:
    p = subprocess.run(["bash", *argv], capture_output=True, text=True, timeout=120)
    if p.returncode:
        lines = (p.stderr or p.stdout).strip().splitlines()
        raise Refused(lines[0].removeprefix("error: ") if lines else f"{argv[0]} failed")
    return p.stdout


def ship(message: str, paths: list[pathlib.Path]) -> None:
    """A record written here reaches the other machines through the home's own door."""
    if not (HOME / ".git").exists() or not paths:
        return
    door = ROOT / "bin/vault/home-sync.sh"
    rel = [str(p.relative_to(HOME)) for p in paths]
    p = subprocess.run(["bash", str(door), "ship", message, *rel], capture_output=True, text=True, timeout=180)
    if p.returncode:
        print("meetings: the record is written but not yet shipped to the other machines", file=sys.stderr)


def read_json(path: pathlib.Path) -> dict:
    try:
        d = json.loads(path.read_text(encoding="utf-8"))
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def records() -> list[pathlib.Path]:
    return sorted((p.parent for p in MEETINGS.glob("*/*/meeting.json")), key=lambda d: d.name, reverse=True)


def find(record_id: str) -> pathlib.Path:
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", record_id):
        raise Refused("that is not a record id")
    for d in records():
        if d.name == record_id:
            return d
    raise Refused(f"no meeting record {record_id}")


def summary(d: pathlib.Path) -> dict:
    m = read_json(d / "meeting.json")
    return {"id": d.name, "workspace": d.parent.name, "title": m.get("title") or d.name,
            "date": str(m.get("started_at", ""))[:10], "platform": m.get("platform", ""),
            "source": m.get("source", ""), "classification": m.get("classification", "internal"),
            "has_transcript": (d / "transcript.md").is_file(),
            "bot": (d / "vexa.json").is_file() and not (d / "transcript.md").is_file()}


def transcript_of(d: pathlib.Path) -> dict:
    v = read_json(d / "vexa.json")
    q = urllib.parse.quote
    return engine_get(f"/transcripts/{q(v.get('platform', ''), safe='')}/{q(v.get('native_id', ''), safe='')}")


def lines(segments: list) -> list[str]:
    return [f"**{s.get('speaker') or 'Someone'}:** {str(s.get('text', '')).strip()}"
            for s in segments if str(s.get("text", "")).strip()]


def keep(d: pathlib.Path) -> bool:
    """Write the transcript of an ended bot meeting into its record, once."""
    if not (d / "vexa.json").is_file() or (d / "transcript.md").is_file():
        return False
    t = transcript_of(d)
    said = lines(t.get("segments") or [])
    if t.get("status") not in ENDED or not said:
        return False
    with tempfile.NamedTemporaryFile("w", suffix=".md", encoding="utf-8", delete=False) as fh:
        fh.write(f"# {summary(d)['title']}\n\n" + "\n\n".join(said) + "\n")
    try:
        run(str(STORE), "put", d.name, fh.name, "--as", "transcript")
    finally:
        os.unlink(fh.name)
    ship(f"meeting {d.name}: the transcript", [d / "transcript.md", d / "meeting.json", d / ".state"])
    return True


def sync() -> int:
    kept = 0
    for d in records():
        try:
            kept += keep(d)
        except Refused as exc:
            print(f"meetings: {d.name}: {exc}", file=sys.stderr)
    return kept


def engine() -> dict:
    try:
        engine_get("/bots/status")
        return {"ok": True, "why": ""}
    except Refused as exc:
        return {"ok": False, "why": str(exc)}


def cmd_list(a) -> dict:
    state = engine()
    if a.sync and state["ok"]:
        sync()
    return {"engine": state, "meetings": [summary(d) for d in records()]}


def cmd_show(a) -> dict:
    d = find(a.id)
    out = summary(d)
    path = d / "transcript.md"
    out["transcript"] = path.read_text(encoding="utf-8") if path.is_file() else ""
    out["live"], out["status"], out["why"] = [], "", ""
    if out["bot"]:
        try:
            t = transcript_of(d)
            out["status"], out["live"] = t.get("status", ""), lines(t.get("segments") or [])
        except Refused as exc:
            out["why"] = str(exc)
    return out


def cmd_send(a) -> dict:
    if not re.fullmatch(r"https://[^\s\"'<>]+", a.url):
        raise Refused("give the meeting's https link")
    if not URL or not KEY:
        raise Refused("no meeting engine is set up on this machine")
    os.environ["VEXA_API_URL"], os.environ["VEXA_API_KEY"] = URL, KEY
    said = run(str(BOT), "join", a.url, "--workspace", a.workspace)
    hit = re.search(r"^dispatched\t([a-z_]+)/(\S+)\t", said, re.M)
    if not hit:
        raise Refused("the engine did not confirm the bot")
    platform, native = hit.group(1), hit.group(2)
    title = " ".join((a.title or f"Meeting {native}").split())[:120]
    known = platform if platform in ("google_meet", "zoom", "teams", "jitsi", "ping") else "other"
    d = pathlib.Path(run(str(STORE), "new", a.workspace, title, "--title", title, "--source", "bot",
                         "--platform", known, "--classification", a.classification).strip().splitlines()[-1])
    (d / "vexa.json").write_text(json.dumps({"platform": platform, "native_id": native}) + "\n", encoding="utf-8")
    ship(f"meeting {d.name}: the bot is sent", [d / "meeting.json", d / ".state", d / "vexa.json"])
    return summary(d)


def cmd_stop(a) -> dict:
    d = find(a.id)
    v = read_json(d / "vexa.json")
    if not v:
        raise Refused("this record has no bot")
    os.environ["VEXA_API_URL"], os.environ["VEXA_API_KEY"] = URL, KEY
    run(str(BOT), "stop", f"{v['platform']}/{v['native_id']}")
    try:
        keep(d)
    except Refused:
        pass  # still ending: the next sync keeps it
    return summary(d)


def main() -> int:
    ap = argparse.ArgumentParser(prog="meetings.sh")
    sub = ap.add_subparsers(dest="verb", required=True)
    sub.add_parser("list").add_argument("--sync", action="store_true")
    sub.add_parser("show").add_argument("id")
    send = sub.add_parser("send")
    send.add_argument("url")
    send.add_argument("--title", default="")
    send.add_argument("--workspace", default="work", choices=["work", "personal"])
    send.add_argument("--classification", default="internal",
                      choices=["internal", "confidential", "restricted", "private"])
    sub.add_parser("stop").add_argument("id")
    sub.add_parser("sync")
    a = ap.parse_args()
    try:
        out = {"kept": sync()} if a.verb == "sync" else {"list": cmd_list, "show": cmd_show,
                                                         "send": cmd_send, "stop": cmd_stop}[a.verb](a)
    except Refused as exc:
        print(f"meetings: {exc}", file=sys.stderr)
        return 1
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
