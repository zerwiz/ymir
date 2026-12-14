"""`ymir <verb>` — the one console entry point."""
from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path
from typing import Sequence

from ymir import __version__, doctor, fleet, proc, registry, registry_api, toon, tripwire
from ymir.errors import YmirError
from ymir.resolve import Resolver


def _doctor(args: argparse.Namespace) -> int:
    results = doctor.run(Resolver())
    print(toon.table("doctor", doctor.Result._fields, results))
    failing = sum(r.status in doctor.FAILING for r in results)
    if failing:
        print(f"verdict: FAIL — {failing} failing of {len(results)}")
        return 1
    print(f"verdict: OK — {len(results)} rows, none failing")
    return 0


def _tripwire(args: argparse.Namespace) -> int:
    try:
        return tripwire.run(Path(args.tree), args.task)
    except YmirError as error:  # 2, not 1: a tree that cannot be searched is neither clean nor tripped
        print(f"ymir: {error}", file=sys.stderr)
        return 2


# The verbs whose work lives behind a door of its own. Everything after the verb is the door's to read,
# `--help` included, so each is described once: where it is built.
DOORS: dict[str, tuple[tuple[str, ...], str]] = {
    "sessions": (("bin/records/sessions.sh",), "every agent session, from every tool; the fleet scanner"),
    "work": (("bin/fleet/work.sh",), "the work road: mode, models per role, send an ask, intake"),
    "projects": (("bin/records/projects.sh",), "every project: worktrees, PRs, kit"),
    "landing": (("bin/forge/landing_owed.py",), "finished work with no PR: owed · clock · refused"),
    "hermes": ((), "Ymir in Hermes: seat · doctor · wait-worker"),
    "wait-worker": (("wait-worker",), "a finished herdr worker wakes the Hermes session that asked"),
}


def _door(argv: Sequence[str]) -> int | None:
    """Run a verb's own door and hand back its exit, or None when argv names no door."""
    if list(argv[:2]) == ["doctor", "hermes"]:
        verb, words = "hermes", ["doctor", *argv[2:]]
    elif argv and argv[0] in DOORS:
        verb, words = argv[0], list(argv[1:])
    else:
        return None
    root = Resolver().root()
    env = dict(os.environ)
    target = DOORS[verb][0]
    if verb in ("hermes", "wait-worker"):
        env["PYTHONPATH"] = os.pathsep.join(filter(None, [str(Path(root) / "src"), env.get("PYTHONPATH")]))
        command = [sys.executable, "-m", "ymir_runtime.hermes", *target, *words]
    elif target[0].endswith(".py"):
        command = [sys.executable, str(Path(root) / target[0]), *words]
    else:
        command = ["bash", str(Path(root) / target[0]), *words]
    return proc.passthrough(command, env)


def _registry(args: argparse.Namespace) -> int:
    resolver = Resolver()
    words = list(args.words)
    if words == ["serve"]:
        return registry_api.serve(resolver)
    if words == ["write"]:
        path, index = registry.write(resolver)
        print(registry.header(index))
        print(f"wrote {path} · {len(index['rows'])} rows")
        return 0
    index, note = registry.load(resolver)
    kind = registry.kind_of(words[0]) if words else ""
    query = " ".join(words[1:] if kind else words)
    rows = registry.select(index, kind, query)
    if args.json:
        print(json.dumps({**index, "note": note, "rows": rows}))
    elif not words:
        print(registry.header(index, note))
        print(registry.overview(index))
        print(registry.table(registry.select(index, "machine")))
    else:
        print(registry.header(index, note))
        print(registry.table(rows, full=bool(query) and len(rows) <= 5) if rows else f"nothing matches: {' '.join(words)}")
    return 0 if rows else 1


def _fleet(args: argparse.Namespace) -> int:
    rows = fleet.collect(Resolver())
    print(toon.table("seats", ("seat", "record"), rows))
    # a seat that said nothing is not a fault of this run; one that answered and could not be read is
    return 1 if any(v.startswith("unread") and not v.startswith("unread — no answer") for _, v in rows) else 0


def parser() -> argparse.ArgumentParser:
    top = argparse.ArgumentParser(prog="ymir", description="The Ymir core.")
    top.add_argument("--version", action="version", version=f"ymir {__version__}")
    verbs = top.add_subparsers(dest="verb", metavar="<verb>")
    verb = verbs.add_parser(
        "doctor", help="is this seat healthy? currency, units, doors, a2a, arm, one-home",
        description=doctor.__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="exit 0: nothing failing · exit 1: a FAIL or STALE row · exit 2: wrong usage",
    )
    verb.set_defaults(run=_doctor)
    for name, (_, about) in DOORS.items():
        verbs.add_parser(name, help=about, add_help=False)
    verb = verbs.add_parser(
        "tripwire", help="is a worker file planted in a judge's tree? a tripped wire voids its verdict",
        description=tripwire.__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    verb.add_argument("tree", help="the root of the judge's git tree")
    verb.add_argument("--task", default="", help="the judged errand: its <task>.status is a worker file too")
    verb.set_defaults(run=_tripwire)
    verb = verbs.add_parser(
        "registry", help="where is X, who runs it, is it up: machines, errands, repos, plans, doors, teams",
        description=registry.__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="exit 0: answered · exit 1: nothing matched, or the index cannot be read · exit 2: wrong usage",
    )
    verb.add_argument("words", nargs="*", help="a kind, words to find, or: write · serve")
    verb.add_argument("--json", action="store_true", help="the answer as JSON")
    verb.set_defaults(run=_registry)
    verb = verbs.add_parser(
        "fleet", help="collect a capability record from every seat that answers",
        description=fleet.__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="exit 0: every seat that answered was read · exit 1: a seat refused the key or could not measure · exit 2: wrong usage",
    )
    verb.add_argument("action", choices=("collect",))
    verb.set_defaults(run=_fleet)
    return top


def main(argv: Sequence[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    try:
        done = _door(argv)
    except YmirError as error:
        print(f"ymir: {error}", file=sys.stderr)
        return 1
    if done is not None:
        return done
    top = parser()
    try:
        args = top.parse_args(argv)
    except SystemExit as stop:
        return int(stop.code or 0)
    if not args.verb:
        top.print_help(sys.stderr)
        return 2
    try:
        return args.run(args)
    except BrokenPipeError:  # `ymir registry plan | head`: the reader left, nothing is wrong
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        return 0
    except YmirError as error:
        print(f"ymir: {error}", file=sys.stderr)
        return 1
