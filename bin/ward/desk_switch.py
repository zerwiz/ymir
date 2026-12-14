#!/usr/bin/env python3
"""desk_switch.py — what the operator switched off at the desk, read one way by every ward (plan 404).

The desk (`gimle-svc stop NAME`) leaves one mark per switched-off service in ~/.local/state/gimle/switched-off/<name>
(GIMLE_SWITCH_DIR) and removes it on start. The operator's list (<home>/config/gimle/services.yaml, or
GIMLE_SERVICES_FILE) says which units, containers and address each name stands for. The older record
<home>/state/desk-switches.json is still read.

  desk_switch.py hosts     one address per line that is switched off (for shell wards)
  desk_switch.py names     every switched-off name, unit and container

The home is YMIR_HOME, as the caller resolved it (bin/vault/hoard-lib.sh); without it no service list is read.
"""
# card:
#   id: desk-switch
#   does: name what the operator switched off at the desk: services, their units, containers and addresses
#   when: a ward is about to call a stopped service or surface a fault
#   run: bin/ward/desk_switch.py hosts|names
#   effect: read
#   test: bin/ward/tests/test_box_ledger.sh
#   reason: each ward read the switch its own way, and two read a file nobody writes (plan 404)
# end card
from __future__ import annotations

import json
import os
import re
import sys

OFF_WORDS = ("off", "stopped", "disabled", "inactive")


def _read(path: str) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


def switch_dir() -> str:
    return os.path.expanduser(os.environ.get("GIMLE_SWITCH_DIR", "").strip() or "~/.local/state/gimle/switched-off")


def marks() -> set[str]:
    try:
        return set(os.listdir(switch_dir()))
    except OSError:
        return set()


def services(home: str) -> list[dict]:
    path = os.environ.get("GIMLE_SERVICES_FILE", "").strip()
    path = os.path.expanduser(path) if path else os.path.join(home, "config", "gimle", "services.yaml") if home else ""
    if not path:
        return []
    try:
        import yaml  # noqa: PLC0415 — only needed when something is switched off

        rows = (yaml.safe_load(_read(path)) or {}).get("services") or []
    except Exception:  # no yaml, or a list that does not parse: the bare names still count
        return []
    return [r for r in rows if isinstance(r, dict) and r.get("name")]


def recorded(state_dir: str) -> set[str]:
    """Names the older desk-switches.json reports off."""
    try:
        doc = json.loads(_read(os.path.join(state_dir, "desk-switches.json")) or "{}") if state_dir else {}
    except ValueError:
        return set()
    rows = doc.get("services", doc) if isinstance(doc, dict) else doc
    items = rows.items() if isinstance(rows, dict) else ((r.get("service"), r) for r in rows if isinstance(r, dict))
    out = set()
    for name, row in items:
        st = row.get("state") if isinstance(row, dict) else row
        if name and str(st).lower() in OFF_WORDS:
            out.add(str(name))
    return out


def switched_off(home: str, state_dir: str = "") -> tuple[set[str], set[str]]:
    """(names, hosts): every switched-off service, unit and container name, and every address they serve."""
    state_dir = state_dir or (os.path.join(home, "state") if home else "")
    names = marks() | recorded(state_dir)
    hosts: set[str] = set()
    if not names:
        return names, hosts
    for svc in services(home):
        if svc["name"] not in names:
            continue
        for key in ("units", "system_units", "sudo_units", "containers"):
            names |= {str(u) for u in svc.get(key) or []}
        if svc.get("url"):
            hosts.add(re.sub(r"^https?://", "", str(svc["url"])).split("/")[0])
    return names, hosts


def main(argv: list[str]) -> int:
    if argv[:1] in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    if len(argv) != 1 or argv[0] not in ("hosts", "names"):
        print("usage: desk_switch.py hosts|names", file=sys.stderr)
        return 2
    names, hosts = switched_off(os.environ.get("YMIR_HOME", ""))
    for item in sorted(hosts if argv[0] == "hosts" else names):
        print(item)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
