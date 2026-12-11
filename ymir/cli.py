"""`ymir <verb>` — the one console entry point."""
from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path
from typing import Sequence

from ymir import __version__, doctor, proc, toon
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


# The verbs whose work lives behind a door of its own. Everything after the verb is the door's to read,
# `--help` included, so each is described once: where it is built.
DOORS: dict[str, tuple[tuple[str, ...], str]] = {
    "sessions": (("bin/records/sessions.sh",), "every agent session, from every tool; the fleet scanner"),
    "work": (("bin/fleet/work.sh",), "the work road: mode, models per role, send an ask, intake"),
    "projects": (("bin/records/projects.sh",), "every project: worktrees, PRs, kit"),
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
    else:
        command = ["bash", str(Path(root) / target[0]), *words]
    return proc.passthrough(command, env)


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
    except YmirError as error:
        print(f"ymir: {error}", file=sys.stderr)
        return 1
