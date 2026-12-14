"""`ymir sessions <verb>` — the scanner's verbs (the older seat-index verbs live in sessions_index.py)."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Sequence

from . import api, collect, digest, report, score, ship, store
from .common import CODE_ROOT, NOT_SET_UP, NotSetUp, ScanError, environment, fleet

VERBS = ("collect", "ship", "sync", "ingest", "report", "migrate", "score", "nightly", "digest", "serve")


def parser() -> argparse.ArgumentParser:
    top = argparse.ArgumentParser(prog="ymir sessions", description="The fleet session scanner (plan 368).")
    verbs = top.add_subparsers(dest="verb", required=True)
    for name, about in (("collect", "read what is new on this machine"), ("sync", "collect, then ship (the hourly job)")):
        verb = verbs.add_parser(name, help=about)
        verb.add_argument("--since", type=float, default=30, help="first read of a file: skip if older than this many days")
        verb.add_argument("--all", action="store_true", help="read all history")
    verbs.add_parser("ship", help="send new lines to the heart")
    verbs.add_parser("ingest", help="(on the heart) load NDJSON from stdin into Postgres")
    verbs.add_parser("migrate", help="create the tables; safe to repeat")
    verb = verbs.add_parser("report", help="failure rate by seat, project, tool, script, model and day")
    verb.add_argument("--from", dest="sources", action="append", type=Path,
                      help="an NDJSON file or a folder of them (default: this seat's)")
    verb.add_argument("--days", type=float)
    verb.add_argument("--json", action="store_true")
    verb.add_argument("--public", action="store_true", help="hide machine, project and private tool names")
    verb = verbs.add_parser("score", help="julia gives each unscored failure a cause and a risk")
    verb.add_argument("--limit", type=int, default=500)
    for name, about in (("digest", "worst classes → tickets and lessons"), ("nightly", "score, then digest")):
        verb = verbs.add_parser(name, help=about)
        verb.add_argument("--days", type=int, default=1)
        verb.add_argument("--dry-run", action="store_true", help="write no ticket and no lesson")
    verb = verbs.add_parser("serve", help="the read-only JSON API, loopback only")
    verb.add_argument("--port", type=int, help=f"default $YMIR_SESSIONS_API_PORT or {api.DEFAULT_PORT}")
    return top


def run(args: argparse.Namespace) -> int:
    env = environment(None)
    since = None if getattr(args, "all", False) else getattr(args, "since", None)
    if args.verb == "collect":
        print(json.dumps(collect.collect(env, since)))
    elif args.verb == "ship":
        print(json.dumps(ship.ship(env)))
    elif args.verb == "sync":
        print(json.dumps({**collect.collect(env, since), **ship.ship(env)}))
    elif args.verb == "ingest":
        rows = [json.loads(line) for line in sys.stdin if line.strip()]
        print(json.dumps(store.Store(env).ingest(rows)))
    elif args.verb == "migrate":
        store.Store(env).migrate()
        print("migrated")
    elif args.verb == "report":
        rows = report.load(args.sources or [collect.outbox(env)])
        if args.public:
            roles = {name: ",".join(row.get("roles", [])) for name, row in fleet(env).get("hosts", {}).items()}
            own = {p.name for folder in ("bin", "scripts", "tools", "tests") for p in (CODE_ROOT / folder).rglob("*.*")}
            rows = report.publish(rows, roles, own)
        built = report.build(rows, args.days)
        print(json.dumps(built, indent=1) if args.json else report.markdown(built))
    elif args.verb == "score":
        print(json.dumps(score.score(store.Store(env), env, args.limit)))
    elif args.verb in ("digest", "nightly"):
        database = store.Store(env)
        unscored = False
        if args.verb == "nightly":
            try:
                done = score.score(database, env, 2000)
                unscored = done["scored"] < done.get("asked", 0)
                print(json.dumps(done))
            except ScanError as error:  # a silent julia never stops the tickets
                unscored = True
                print(f"ymir sessions: {error}", file=sys.stderr)
            if unscored:
                print("ymir sessions: julia did not answer for every failure; the tickets are filed unscored")
        print(json.dumps(digest.digest(database, env, days=args.days, dry_run=args.dry_run, unscored=unscored)))
    elif args.verb == "serve":
        port = args.port or int(env.get("YMIR_SESSIONS_API_PORT") or api.DEFAULT_PORT)
        httpd = api.server(store.Store(env), "127.0.0.1", port)
        print(f"sessions API on http://127.0.0.1:{port}/sessions/summary", flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    args = parser().parse_args(argv)
    try:
        return run(args)
    except NotSetUp as error:
        print(f"ymir sessions: {error}", file=sys.stderr)
        return NOT_SET_UP
    except ScanError as error:
        print(f"ymir sessions: {error}", file=sys.stderr)
        return 1
