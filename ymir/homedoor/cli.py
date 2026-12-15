"""home_door.py — the heart is the one data store; a seat writes through it.

  serve                          the heart's door (loopback; the token ward faces the tailnet)
  mode                           off | heart | seat — what this machine is
  begin                          send the journal, refresh the backup
  ship "<message>" <path>…       send the named files (exit 3: the heart refused a stale write)
  append <path> "<line>"         add one line to an append-only log
  read <path>                    the heart's copy of a file
  take <path>                    after a refusal: set your version aside, take the heart's copy
  sync                           one cycle: logs, journal, backup (the timer and session start)
  status                         journal depth, refused writes, backup age
  plan --ledger L --name N --body-file F --row R [--seed-file F] [--floor N]
  migrate [--apply]              this seat's unshared files, once, by name (a dry run without --apply)
  check                          the canary: a write lands on the heart and the backup is fresh

The door is ON when the fleet registry says "home_door": true, or YMIR_HOME_DOOR=1; YMIR_HOME_DOOR=0
turns it off for one command. Env: YMIR_HOME_DOOR_URL · YMIR_HOME_DOOR_PORT · YMIR_HOME_DOOR_STATE ·
YMIR_HOME_DOOR_REQUIRE_LIVE=1 (a queued write is exit 5) · YMIR_HOME_DOOR_FRESH_S (900)
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import urlencode

from ymir.errors import YmirError
from ymir.homedoor import client, server
from ymir.homedoor.common import DoorError
from ymir.resolve import Resolver

CANARY_LOG = "hodd/memory/comms/home-canary.jsonl"


def mode(resolver: Resolver) -> str:
    switch = resolver.env.get("YMIR_HOME_DOOR", "")
    if switch == "0":
        return "off"
    fleet = resolver.fleet()
    if switch != "1":
        try:
            if json.loads(fleet.path.read_text(encoding="utf-8")).get("home_door") is not True:
                return "off"
        except (OSError, ValueError, AttributeError):
            return "off"
    return "heart" if fleet.is_heart else "seat"


def heart_url(resolver: Resolver) -> str:
    explicit = resolver.env.get("YMIR_HOME_DOOR_URL")
    if explicit:
        return explicit
    fleet, port = resolver.fleet(), resolver.port("home_door")
    if fleet.is_heart:
        return f"http://127.0.0.1:{port}"
    address = fleet.tailnet(fleet.heart).split("://")[-1].split(":")[0].split("/")[0] if fleet.heart else ""
    if not address:
        raise YmirError("the fleet registry names no tailnet address for the heart")
    return f"http://{address}:{port}"


def state_dir(resolver: Resolver) -> Path:
    explicit = resolver.env.get("YMIR_HOME_DOOR_STATE")
    if explicit:
        return Path(explicit)
    visible = resolver.home() / "state" / "home-queue"
    base = resolver.env.get("XDG_STATE_HOME") or str(resolver.user_home / ".local" / "state")
    old = Path(base) / "ymir" / "home-door"
    if not visible.exists() and old.is_dir():
        import shutil
        visible.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(old), str(visible))
    return visible


def seat(resolver: Resolver) -> client.Seat:
    heart = client.Heart(heart_url(resolver), client.ward_header(resolver.root()))
    return client.Seat(resolver.home(), state_dir(resolver), heart, resolver.hostname)


def age(seconds: float) -> str:
    return f"{int(seconds // 60)} min" if seconds >= 60 else f"{int(seconds)} s"


def backup_line(me: client.Seat) -> str:
    at = me.notes()["refreshed_at"]
    return f"the backup is {age(time.time() - at)} old" if at else "the backup was never refreshed from the heart"


def say_refused(report: dict) -> None:
    for why in report["refused"]:
        print(f"home-door: REFUSED — {why}", file=sys.stderr)
    if report["refused"]:
        print("help: your file is untouched here. Run: bin/vault/home-door.sh take <path> — your version is set "
              "aside, the heart's copy takes its place; make your change in it and ship again. The refusal clears "
              "when that path ships, and the canary stops asking for a hand.", file=sys.stderr)


def cmd_ship(me: client.Seat, args) -> int:
    before = set(me.refused())
    report = me.ship(args.message, args.paths)
    say_refused(report)
    live = os.environ.get("YMIR_HOME_DOOR_REQUIRE_LIVE") == "1"
    if live:
        me.settle_refused(before)
    if report["down"]:
        print(f"home-door: QUEUED, not saved — {report['down']}; {report['depth']} write(s) wait in "
              f"state/home-queue and are sent in order when the heart answers")
        return 5 if live else 0
    if report["refused"]:
        return 3
    print("home-door: shipped to the heart" if report["queued"] else "home-door: nothing changed in the named paths")
    return 0


def cmd_sync(me: client.Seat, args) -> int:
    report = me.sync()
    say_refused(report)
    refreshed = report["refreshed"]
    print("home-door[1]{sent,depth,refused,backup,held}:")
    print(f'  {len(report["sent"])},{report["depth"]},{report["refused_total"]},'
          f'"{refreshed["head"][:9] if refreshed else "stale: " + report["why"]}",'
          f'{len(refreshed["held"]) if refreshed else 0}')
    for rel in (refreshed or {}).get("held", [])[:20]:
        print(f"  held here, not shipped: {rel}")
    for rel in (refreshed or {}).get("restored", []):
        print(f"  RESTORED, was missing here (a seat cannot delete; restored.log): {rel}")
    return 0


def cmd_begin(me: client.Seat, args) -> int:
    report = me.sync()
    say_refused(report)
    if report["why"]:
        print(f"home-door: {report['why']} — reading the backup; {backup_line(me)}; "
              f"{report['depth']} write(s) queued", file=sys.stderr)
    for rel in (report["refreshed"] or {}).get("held", [])[:20]:
        print(f"home-door: not refreshed, you have changes in it: {rel}", file=sys.stderr)
    for rel in (report["refreshed"] or {}).get("restored", []):
        print(f"home-door: RESTORED, was missing here (a seat cannot delete; restored.log): {rel}", file=sys.stderr)
    return 0


def cmd_status(me: client.Seat, args) -> int:
    notes = me.notes()
    at = notes["refreshed_at"]
    print("home-door[1]{journal,refused,held,backup_age_s}:")
    print(f"  {len(me.pending())},{len(me.refused())},{len(notes['held'])},{int(time.time() - at) if at else -1}")
    for file in me.refused()[:20]:
        print(f"  refused: {file} — {json.loads(file.read_text()).get('why', '')}")
    return 0


def cmd_check(me: client.Seat, args) -> int:
    """The canary's link. One sentence, and exit 1 when the home road is broken on this seat."""
    me.heart.timeout = 6       # a dead heart is said in words, inside the canary's own deadline
    nonce = f"{me.name}-{int(time.time())}-{os.getpid()}"
    line = json.dumps({"seat": me.name, "at": int(time.time()), "nonce": nonce}).encode() + b"\n"
    report = me.append(CANARY_LOG, line)
    depth = len(me.pending())
    if report["down"]:
        print(f"{depth} write(s) wait in this seat's journal: {report['down']}")
        return 1
    if me.refused():
        print(f"{len(me.refused())} write(s) were refused by the heart and wait for a hand (home_door.py status)")
        return 1
    try:
        landed = nonce.encode() in base64.b64decode(me.heart.call(f"/v1/read?path={CANARY_LOG}")["content"])
    except (client.Down, DoorError) as why:
        print(f"the write could not be read back from the heart: {why}")
        return 1
    if not landed:
        print("the heart answered, but the write is not in its copy")
        return 1
    if mode(Resolver()) == "heart":
        print("a write lands on the heart")
        return 0
    refreshed, why = me.try_refresh()
    limit = int(os.environ.get("YMIR_HOME_DOOR_FRESH_S") or 900)
    if not refreshed:
        print(f"the write landed, but the backup cannot be refreshed: {why}; {backup_line(me)}")
        return 1
    if time.time() - me.notes()["refreshed_at"] > limit:
        print(f"the backup is stale: {backup_line(me)}")
        return 1
    held = f"; {len(refreshed['held'])} file(s) here are not shipped" if refreshed["held"] else ""
    print(f"a write lands on the heart and the backup is fresh{held}")
    return 0


def on_the_heart(resolver: Resolver, *args: str) -> int:
    """The heart's tree IS the record: its own files are committed in place, never sent to itself
    (a log sent to the file that already holds it would be written twice)."""
    env = {**os.environ, "YMIR_HOME": str(resolver.home()), "YMIR_HOME_DOOR": "0"}
    door = resolver.root() / "bin" / "vault" / "home-sync.sh"
    return subprocess.run(["bash", str(door), *args], env=env).returncode


def cmd_plan(me: client.Seat, args) -> int:
    seed = Path(args.seed_file).read_text() if args.seed_file else ""
    try:
        answer = me.claim_plan(args.ledger, args.name, Path(args.body_file).read_text(), args.row, seed, args.floor)
    except client.Down as why:
        print(f"home-door: no plan number while the heart is away ({why}) — the heart is the one writer of "
              "numbers. Write the draft under another name and claim a number later.", file=sys.stderr)
        return 1
    if answer.get("backup"):
        print(f"home-door: claimed, but the backup was not refreshed: {answer['backup']}", file=sys.stderr)
    print(f"{answer['number']}\t{answer['path']}")
    return 0


def cmd_migrate(me: client.Seat, args) -> int:
    heart = mode(Resolver()) == "heart"
    report = me.migrate(args.apply and not heart)
    print(f"migrate[{len(report['send'])}]{{send}}:")
    for rel in report["send"]:
        print(f"  {rel}")
    print(f"held[{len(report['held'])}]{{path,why}}:")
    for rel, why in report["held"]:
        print(f'  "{rel}","{why}"')
    if not args.apply:
        print("dry run — nothing sent. Send them: home_door.py migrate --apply")
        return 0
    if heart:
        if not report["send"]:
            return 0
        return on_the_heart(Resolver(), "ship", "home: the heart commits its own files", *report["send"])
    flush = report.get("flush", {"refused": [], "down": "", "sent": []})
    say_refused(flush)
    if flush["down"]:
        print(f"queued: {flush['down']}")
    print(f"sent {len(flush['sent'])}, refused {len(flush['refused'])}, queued {len(me.pending())}")
    return 3 if flush["refused"] else 0


def parser() -> argparse.ArgumentParser:
    top = argparse.ArgumentParser(prog="home_door.py", description=__doc__,
                                  formatter_class=argparse.RawDescriptionHelpFormatter)
    verbs = top.add_subparsers(dest="verb", metavar="<verb>")
    for name in ("serve", "mode", "begin", "sync", "status", "check"):
        verbs.add_parser(name)
    ship = verbs.add_parser("ship")
    ship.add_argument("message")
    ship.add_argument("paths", nargs="+")
    append = verbs.add_parser("append")
    append.add_argument("path")
    append.add_argument("line")
    verbs.add_parser("read").add_argument("path")
    verbs.add_parser("take").add_argument("path")
    plan = verbs.add_parser("plan")
    for flag in ("--ledger", "--name", "--body-file", "--row"):
        plan.add_argument(flag, required=True)
    plan.add_argument("--seed-file")
    plan.add_argument("--floor", type=int, default=0)
    verbs.add_parser("migrate").add_argument("--apply", action="store_true")
    return top


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    if not args.verb:
        print(__doc__)
        return 2
    resolver = Resolver()
    try:
        if args.verb == "mode":
            print(mode(resolver))
            return 0
        if args.verb == "serve":
            return server.serve(resolver.home(), resolver.root(), resolver.port("home_door"))
        if args.verb == "check" and mode(resolver) == "off":
            print("the home door is not switched on for this fleet")
            return 0
        if mode(resolver) == "heart" and args.verb in ("begin", "sync", "status", "ship"):
            if args.verb == "ship":
                return on_the_heart(resolver, "ship", args.message, *args.paths)
            return on_the_heart(resolver, "status" if args.verb == "status" else "begin")
        me = seat(resolver)
        if args.verb == "append":
            report = me.append(args.path, args.line.encode())
            say_refused(report)
            print("queued" if report["down"] else "appended" if not report["refused"] else "refused")
            return 3 if report["refused"] else 0
        if args.verb == "read":
            answer = me.heart.call("/v1/read?" + urlencode({"path": args.path}))
            sys.stdout.buffer.write(base64.b64decode(answer["content"]))
            return 0
        if args.verb == "take":
            aside = me.take(args.path)
            print(f"{args.path} is the heart's copy now" + (f"; yours is at {aside}" if aside else ""))
            return 0
        return {"begin": cmd_begin, "ship": cmd_ship, "sync": cmd_sync, "status": cmd_status,
                "check": cmd_check, "plan": cmd_plan, "migrate": cmd_migrate}[args.verb](me, args)
    except (YmirError, DoorError, client.Down) as error:
        print(f"home-door: {error}", file=sys.stderr)
        return 1
