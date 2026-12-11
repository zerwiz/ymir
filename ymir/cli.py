"""`ymir <verb>` — the one console entry point."""
from __future__ import annotations

import argparse
import json
import os
import sys
from typing import Sequence

from ymir import __version__, doctor, registry, registry_api, toon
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
    verb = verbs.add_parser(
        "registry", help="where is X, who runs it, is it up: machines, errands, repos, plans, doors, teams",
        description=registry.__doc__, formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="exit 0: answered · exit 1: nothing matched, or the index cannot be read · exit 2: wrong usage",
    )
    verb.add_argument("words", nargs="*", help="a kind, words to find, or: write · serve")
    verb.add_argument("--json", action="store_true", help="the answer as JSON")
    verb.set_defaults(run=_registry)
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
    except BrokenPipeError:  # `ymir registry plan | head`: the reader left, nothing is wrong
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        return 0
    except YmirError as error:
        print(f"ymir: {error}", file=sys.stderr)
        return 1
