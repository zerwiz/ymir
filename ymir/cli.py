"""`ymir <verb>` — the one console entry point."""
from __future__ import annotations

import argparse
import sys
from typing import Sequence

from ymir import __version__, doctor, toon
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
    return top


def main(argv: Sequence[str] | None = None) -> int:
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
