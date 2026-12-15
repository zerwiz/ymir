#!/usr/bin/env python3
"""calendar-mirror — show the house calendar's meetings under Vexa's Meetings.

Vexa's own calendar feed refuses private and loopback addresses, so a feed served on this machine
cannot be given to it. This reads the house calendar door (calendar-ask.sh, read-only) and keeps
Vexa's *planned* meetings in step through its API. Every row is made with auto_join OFF, and an
update never sends auto_join, so a choice made in Vexa stays. Only rows this mirror made are ever
changed or removed, and only while they are still planned: deleting a held meeting would delete its
recording and transcript.

  calendar-mirror.py            mirror once
  calendar-mirror.py --check    change nothing; exit 1 unless every upcoming meeting is in Vexa

Environment:
  VEXA_API_URL          default http://127.0.0.1:18056
  VEXA_API_KEY_FILE     required: the Vexa user's API key
  VEXA_MIRROR_STATE     default <home>/state/vexa/calendar-mirror.json
  VEXA_CALENDAR_DOOR    default ~/ymir-runtime/systems/snotra/services/calendar/calendar-ask.sh
  VEXA_MIRROR_DAYS      how far ahead, default 30
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

PLATFORMS = ("google_meet", "zoom", "teams")
PLANNED = ("idle", "scheduled")


def home():
    if os.environ.get("YMIR_HOME"):
        return os.environ["YMIR_HOME"]
    try:
        with open(os.path.expanduser("~/.config/ymir/home")) as fh:
            recorded = fh.readline().strip()
        if recorded:
            return recorded
    except OSError:
        pass
    return os.path.expanduser("~/Documents/ymirhome")


def read_calendar(days, cache):
    """A fresh read into the mirror's own cache: the door's shared cache ignores the window asked."""
    door = os.environ.get("VEXA_CALENDAR_DOOR") or os.path.expanduser(
        "~/ymir-runtime/systems/snotra/services/calendar/calendar-ask.sh")
    # into a file, not a pipe: a reader that exits right after writing cuts a pipe off at 64 KB
    with tempfile.TemporaryFile("w+") as out:
        subprocess.run(["bash", door, "json", f"{days}d", "--refresh", "--cache", cache],
                       stdout=out, stderr=subprocess.DEVNULL, timeout=180)
        out.seek(0)
        text = out.read()
    try:
        result = json.loads(text)
    except ValueError:
        raise SystemExit("calendar-mirror: the calendar door gave no answer; nothing changed")
    if result.get("status") != "ok":
        raise SystemExit(f"calendar-mirror: calendar is {result.get('status')} "
                         f"({result.get('reason')}); nothing changed")
    return result["events"]


def wanted(events, now_ms, days):
    """One row per meeting link: Vexa allows one active row per room, so a series shows its next."""
    rows = {}
    for event in sorted(events, key=lambda e: e["start_ms"]):
        if (event["status"] == "cancelled" or event["all_day"] or event["end_ms"] <= now_ms
                or event["start_ms"] > now_ms + days * 86400000
                or event["conference_type"] not in PLATFORMS):
            continue
        start = datetime.fromtimestamp(event["start_ms"] / 1000, timezone.utc)
        rows.setdefault(event["conference_url"], {
            "title": event["summary"] or "Meeting", "scheduled_at": start.strftime("%Y-%m-%dT%H:%M:%SZ")})
    return rows


class Vexa:
    def __init__(self):
        self.base = os.environ.get("VEXA_API_URL", "http://127.0.0.1:18056").rstrip("/")
        try:
            with open(os.environ.get("VEXA_API_KEY_FILE", "")) as fh:
                self.key = fh.read().strip()
        except OSError:
            raise SystemExit("calendar-mirror: VEXA_API_KEY_FILE must name a file holding the key")

    def call(self, method, path, body=None):
        request = urllib.request.Request(
            self.base + path, None if body is None else json.dumps(body).encode(),
            {"X-API-Key": self.key, "content-type": "application/json"}, method=method)
        try:
            with urllib.request.urlopen(request, timeout=30) as reply:
                raw = reply.read()
                return reply.status, json.loads(raw) if raw else {}
        except urllib.error.HTTPError as err:
            return err.code, {}
        except (OSError, ValueError) as err:
            raise SystemExit(f"calendar-mirror: Vexa does not answer ({type(err).__name__})")

    def meetings(self):
        found, offset = {}, 0
        while True:
            status, body = self.call("GET", f"/meetings?limit=100&offset={offset}")
            if status != 200:
                raise SystemExit(f"calendar-mirror: cannot list Vexa meetings (HTTP {status})")
            page = body.get("meetings") or []
            found.update({row["id"]: row for row in page})
            if len(page) < 100:
                return found
            offset += 100


def mirror(vexa, rows, state):
    """Bring Vexa to `rows`. `state` maps a meeting link to the row this mirror made for it."""
    have = vexa.meetings()
    counts = {"created": 0, "updated": 0, "removed": 0, "already_there": 0, "refused": 0}
    for url in list(state):
        row = have.get(state[url]["id"])
        planned = row is not None and row.get("status") in PLANNED
        if url not in rows:
            if planned:
                status, _ = vexa.call("DELETE", f"/meetings/{state[url]['id']}")
                if status not in (200, 204, 404):
                    counts["refused"] += 1
                    continue
                counts["removed"] += 1
            del state[url]
        elif not planned:
            del state[url]  # held, or removed by hand: the next occurrence gets its own row
    for url, want in rows.items():
        mine = state.get(url)
        if mine:
            if {k: mine[k] for k in want} != want:
                status, _ = vexa.call("PATCH", f"/meetings/{mine['id']}", want)
                if status == 200:
                    mine.update(want)
                    counts["updated"] += 1
                else:
                    counts["refused"] += 1
            continue
        status, row = vexa.call("POST", "/meetings", {**want, "meeting_url": url, "auto_join": False})
        if status == 201:
            state[url] = {"id": row["id"], **want}
            counts["created"] += 1
        elif status == 409:
            counts["already_there"] += 1  # planned by hand, or live now: theirs, not ours
        else:
            counts["refused"] += 1
    return counts


def main():
    check = "--check" in sys.argv[1:]
    days = int(os.environ.get("VEXA_MIRROR_DAYS", "30"))
    path = os.environ.get("VEXA_MIRROR_STATE") or os.path.join(home(), "state", "vexa", "calendar-mirror.json")
    try:
        with open(path) as fh:
            state = json.load(fh)
    except OSError:
        state = {}
    vexa = Vexa()
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    rows = wanted(read_calendar(days, path + ".calendar"), int(time.time() * 1000), days)
    if check:
        have = vexa.meetings()
        missing = [u for u in rows if u in state and state[u]["id"] not in have]
        missing += [u for u in rows if u not in state]
        # a row planned by hand answers 409 on create and is never in `state`: count links Vexa holds
        links = {(r.get("data") or {}).get("meeting_url") or r.get("constructed_meeting_url")
                 for r in have.values()}
        missing = [u for u in missing if u not in links]
        print(f"calendar-mirror: {len(rows)} upcoming meeting(s) with a link, {len(missing)} missing in Vexa")
        return 1 if missing else 0
    counts = mirror(vexa, rows, state)
    with open(path + ".tmp", "w") as fh:
        json.dump(state, fh, indent=1)
    os.chmod(path + ".tmp", 0o600)
    os.replace(path + ".tmp", path)
    print("calendar-mirror: " + f"{len(rows)} upcoming with a link; "
          + ", ".join(f"{k}={v}" for k, v in counts.items()))
    return 1 if counts["refused"] else 0


if __name__ == "__main__":
    sys.exit(main())
