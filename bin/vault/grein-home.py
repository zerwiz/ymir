#!/usr/bin/env python3
"""grein-home.py — lay out and check a Grein's own home (a domain, RULES/01).

A harness treats the folder it starts in as its home. A Grein home gives one domain its
own charter, skills, tools and learnings, and keeps what is private in the user's home.

  grein-home.py list
  grein-home.py seed  <grein> --home DIR [--apply]    lay out what is missing (dry by default)
  grein-home.py check <grein> --home DIR              what is missing, and the charter unfilled

The public half is DIR. The private half (memory, state, inbox) is
`$YMIR_HOME/greinar/<grein>/`, linked into DIR and kept out of its git. Nothing is ever
overwritten or removed, and nothing is committed. This lays out folders only: it seats no
lead and changes nothing about who may dispatch.

Exit: 0 whole (or seeded) · 1 a fault · 2 usage · 3 something is missing or unfilled.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# RULES/01 §2 — the eight Greinar.
GREINAR = {
    "ymirlabs": "Ymir Labs",
    "brokkforge": "Brokk Forge",
    "runestone": "Runestone Labs",
    "muninn": "Muninn Labs",
    "dvalin": "Dvalin",
    "utgard": "Utgard Studios",
    "askr": "Askr",
    "mannheim": "Mannheim",
}
PUBLIC_DIRS = (".agents/skills", ".agents/agents", "tools", "runbooks", "learnings", "projects", "plans")
PRIVATE_DIRS = ("memory", "state", "inbox")
UNFILLED = "(unfilled)"
SECTIONS = (
    ("Who", "The Grein, its lead's name, the companies it serves, the operator."),
    ("What it owns", "Its projects, by registry id."),
    ("What it may do alone", "For example: send workers, open pull requests, commit to its own repositories."),
    ("What always goes to the operator", "Merging, publishing, spending, speaking as the operator, anything about a real person."),
    ("What it reports to the arm", "One line when work starts, finishes, gets stuck, or needs the operator."),
    ("Tools and skills", "See `tools/TOOLS.md` and `.agents/skills/`."),
    ("What it imports", "The fleet core and the fleet overlay. These laws sit on top of them and never replace them."),
)


def charter(grein: str) -> str:
    body = [f"# {GREINAR[grein]} — charter", "", "@~/ymir-runtime/AGENTS.md", ""]
    for title, hint in SECTIONS:
        body += [f"## {title}", "", f"{hint} {UNFILLED}", ""]
    return "\n".join(body)


def files(grein: str) -> dict[str, str]:
    return {
        "AGENTS.md": charter(grein),
        "CLAUDE.md": "@AGENTS.md\n",
        "tools/TOOLS.md": f"# {GREINAR[grein]} — tools\n\nOne line for every tool in this folder.\n",
        ".gitignore": "".join(f"/{name}\n" for name in PRIVATE_DIRS),
    }


def private_root(grein: str) -> Path:
    sys.path.insert(0, str(ROOT / "src"))
    from ymir_runtime import paths

    return Path(paths.resolve(dict(os.environ)).home) / "greinar" / grein


def judge(grein: str, home: Path, private: Path) -> list[tuple[str, str]]:
    """(finding, path) for everything that is not as the layout says."""
    found: list[tuple[str, str]] = []
    for name in PUBLIC_DIRS:
        if not (home / name).is_dir():
            found.append(("missing", name))
    for name in files(grein):
        if not (home / name).is_file():
            found.append(("missing", name))
    for name in PRIVATE_DIRS:
        link, target = home / name, private / name
        if not target.is_dir():
            found.append(("missing", str(target)))
        if not link.exists() and not link.is_symlink():
            found.append(("missing", name))
        elif not (link.is_symlink() and link.resolve() == target.resolve()):
            found.append(("not-private", name))
    ignore = home / ".gitignore"
    if ignore.is_file():
        lines = set(ignore.read_text(encoding="utf-8", errors="replace").split())
        found += [("not-ignored", name) for name in PRIVATE_DIRS if not {f"/{name}", name} & lines]
    agents = home / "AGENTS.md"
    if agents.is_file() and UNFILLED in agents.read_text(encoding="utf-8", errors="replace"):
        found.append(("unfilled", "AGENTS.md"))
    return found


def seed(grein: str, home: Path, private: Path, apply: bool) -> None:
    def say(what: str) -> None:
        print(f"{'made ' if apply else 'would'}  {what}")

    for path in [home / name for name in PUBLIC_DIRS] + [private / name for name in PRIVATE_DIRS]:
        if not path.is_dir():
            say(f"dir   {path}")
            if apply:
                path.mkdir(parents=True, exist_ok=True)
    for name, body in files(grein).items():
        path = home / name
        if not path.exists() and not path.is_symlink():
            say(f"file  {path}")
            if apply:
                path.parent.mkdir(parents=True, exist_ok=True)
                with path.open("x", encoding="utf-8") as handle:
                    handle.write(body)
    for name in PRIVATE_DIRS:
        link = home / name
        if not link.exists() and not link.is_symlink():
            say(f"link  {link} -> {private / name}")
            if apply:
                link.symlink_to(private / name, target_is_directory=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="grein-home.py", description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("list", "seed", "check"))
    parser.add_argument("grein", nargs="?")
    parser.add_argument("--home", default="")
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args(argv)
    if args.action == "list":
        for key, name in GREINAR.items():
            print(f"{key}\t{name}")
        return 0
    if args.grein not in GREINAR:
        parser.error(f"name one Grein: {', '.join(GREINAR)}")
    if not args.home:
        parser.error("--home DIR names the Grein's home")
    home = Path(args.home).expanduser().resolve()
    private = private_root(args.grein)
    if home == ROOT or ROOT in home.parents:
        print("grein-home: a Grein home never stands inside the runtime tree", file=sys.stderr)
        return 1
    if args.action == "seed":
        try:
            seed(args.grein, home, private, args.apply)
        except OSError as exc:
            print(f"grein-home: {exc}", file=sys.stderr)
            return 1
        if not args.apply:
            print("dry run — add --apply to lay it out")
            return 0
    found = judge(args.grein, home, private)
    for finding, path in found:
        print(f"{finding}\t{path}")
    if args.action == "seed":
        # an unfilled charter is expected of a new home; anything else is a failed seed
        return 1 if any(finding != "unfilled" for finding, _ in found) else 0
    return 3 if found else 0


if __name__ == "__main__":
    sys.exit(main())
