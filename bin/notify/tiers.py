#!/usr/bin/env python3
"""tiers.py — the tier of one alarm line: page, digest or off (plan 430).

  tiers.py <source> <severity> <key> <message> <host>     prints: tier <TAB> rule <TAB> window-hours

The table is <home>/config/alarm-tiers.yaml (YMIR_ALARM_TIERS overrides the path); with none, the shipped
config/alarm-tiers.yaml.example. A machine's own rules (machines.<host>.rules) are read first. A line no rule
matches takes `default` (digest). A table that cannot be read never silences: HIGH and CRITICAL page, the rest wait.
Exit: 0 · 2 usage.
"""
# card:
#   id: alarm-tiers
#   does: say which tier one alarm line takes (page, digest or off) from the home's table
#   when: why did an alarm wake the helm or not; which tier is this alert
#   run: bin/notify/tiers.py <source> <severity> <key> <message> <host>
#   effect: read
#   test: bin/notify/tests/test_alarm_tiers.sh
#   reason: send.sh judged only severity; nothing said which class of line is worth a wake
# end card
from __future__ import annotations

import os
import re
import sys

TIERS = ("page", "digest", "off")
SHIPPED = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
                       "config", "alarm-tiers.yaml.example")


def table_path(home: str) -> str:
    named = os.environ.get("YMIR_ALARM_TIERS")
    if named:
        return named
    own = os.path.join(home, "config", "alarm-tiers.yaml") if home else ""
    return own if own and os.path.isfile(own) else SHIPPED


def load(path: str) -> dict:
    import yaml

    with open(path, encoding="utf-8") as handle:
        doc = yaml.safe_load(handle)
    if not isinstance(doc, dict) or not isinstance(doc.get("rules"), list):
        raise ValueError("no rules list")
    return doc


def matches(rule: dict, source: str, severity: str, key: str, message: str) -> bool:
    if rule.get("source") and not re.search(rule["source"], source):
        return False
    if rule.get("severity") and severity not in rule["severity"]:
        return False
    if rule.get("key") and not re.search(rule["key"], key, re.IGNORECASE):
        return False
    if rule.get("message") and not re.search(rule["message"], message, re.IGNORECASE):
        return False
    return True


def tier(source: str, severity: str, key: str, message: str, host: str, home: str) -> tuple[str, str, float]:
    try:
        doc = load(table_path(home))
        own = ((doc.get("machines") or {}).get(host) or {}).get("rules") or []
        for rule in own + doc["rules"]:
            # YAML reads a bare `off` as false
            said = "off" if rule.get("tier") is False else rule.get("tier")
            if said in TIERS and matches(rule, source, severity, key, message):
                return said, str(rule.get("name") or "unnamed"), float(rule.get("window_hours") or 1)
        fallback = doc.get("default")
        return (fallback if fallback in TIERS else "digest"), "default", 1.0
    except Exception as err:  # noqa: BLE001 — a broken table is named, and never swallows a serious line
        print(f"tiers: the alarm table could not be read ({err.__class__.__name__}: {err})", file=sys.stderr)
        return ("page" if severity in ("HIGH", "CRITICAL") else "digest"), "table-unreadable", 1.0


if __name__ == "__main__":
    if sys.argv[1:2] in (["-h"], ["--help"]):
        print(__doc__.split("\n")[0])
        raise SystemExit(0)
    if len(sys.argv) != 6:
        print("usage: tiers.py <source> <severity> <key> <message> <host>", file=sys.stderr)
        raise SystemExit(2)
    got = tier(*sys.argv[1:6], os.environ.get("YMIR_ALARM_HOME") or os.environ.get("YMIR_HOME", ""))
    print(f"{got[0]}\t{got[1]}\t{got[2]:g}")
