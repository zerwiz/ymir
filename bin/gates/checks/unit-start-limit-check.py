#!/usr/bin/env python3
"""unit-start-limit-check.py — every unit Ymir ships that restarts itself carries a start limit, in [Unit].

WHY (2026-12-03). A service that cannot start must stop after a few tries and say why, not restart forever:
kokoro-serve failed and restarted about every 70 s for eight days, each try a 60 s model load. A limit in
[Service] is silently ignored by systemd (see unit-template-check.sh), so the place is checked too.

A unit text — a template (.service, .service.example, a .conf drop-in) or a unit written by a script from a
heredoc — that sets Restart=always or Restart=on-failure must set StartLimitIntervalSec= and StartLimitBurst=
inside its [Unit] section.

    unit-start-limit-check.py [ROOT]      every tracked unit text (tests and history excluded)
    unit-start-limit-check.py FILE…       just these files

Exit: 0 clean · 1 a unit restarts without a limit.
"""
# card:
#   id: unit-start-limit
#   does: check every shipped restarting unit carries StartLimitIntervalSec and StartLimitBurst in [Unit]
#   when: a unit restarts forever; check every restarting unit has a start limit in [Unit]
#   run: bin/gates/checks/unit-start-limit-check.py [ROOT | FILE…]
#   effect: read
#   test: bin/gates/tests/test_unit_start_limit.sh
#   reason: unit-template-check asks systemd about keys it ignores; nothing required a start limit to exist
# end card
from __future__ import annotations

import os
import re
import subprocess
import sys

RESTART = re.compile(r"^Restart=(always|on-failure)\s*$", re.M)
SECTION = re.compile(r"(?:^|[\"'=])\[(\w+)\]\s*$")   # a header, or one opening a heredoc string (want="[Unit]")
EXCLUDE = ("docs/", "history/")


def units_in(text: str) -> list[str]:
    """Split a file into unit texts: each begins at a [Unit] header (a heredoc in a script may hold several)."""
    starts = [m.start() for m in re.finditer(r"^.*\[Unit\]\s*$", text, re.M) if SECTION.search(m.group(0))]
    if not starts:
        return [text]
    return [text[a:b] for a, b in zip(starts, starts[1:] + [len(text)])]


def unit_section(unit: str) -> str:
    out, cur = [], None
    for line in unit.splitlines():
        m = SECTION.search(line)
        if m:
            cur = m.group(1)
            continue
        if cur == "Unit":
            out.append(line)
    return "\n".join(out)


def check(path: str, rel: str) -> list[str]:
    try:
        text = open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return []
    found = []
    for unit in units_in(text):
        if not RESTART.search(unit):
            continue
        sec = unit_section(unit)
        missing = [k for k in ("StartLimitIntervalSec=", "StartLimitBurst=") if not re.search(rf"^{k}", sec, re.M)]
        if missing:
            found.append(f"{rel}: restarts itself ({RESTART.search(unit).group(0).strip()}) with no "
                         f"{' and no '.join(m.rstrip('=') for m in missing)} in [Unit] — add StartLimitIntervalSec=600 "
                         f"and StartLimitBurst=5 under [Unit]")
    return found


def tracked(root: str) -> list[str]:
    out = subprocess.run(["git", "-C", root, "ls-files", "*.service", "*.service.example", "*.service.in",
                          "*.service.d/*.conf", "*.sh", "*.py"], capture_output=True, text=True, check=False).stdout
    return [f for f in out.split("\n") if f and not f.startswith(EXCLUDE) and "/tests/" not in f
            and not f.startswith("tests/") and "/history/" not in f and not f.endswith("unit-start-limit-check.py")]


def main(argv: list[str]) -> int:
    if argv and argv[0] in ("-h", "--help"):
        print(__doc__.split("\n")[0])
        return 0
    if argv and all(os.path.isfile(a) for a in argv):
        files = [(a, a) for a in argv]
    else:
        root = argv[0] if argv else os.getcwd()
        files = [(os.path.join(root, f), f) for f in tracked(root)]
    found = [line for path, rel in files for line in check(path, rel)]
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
