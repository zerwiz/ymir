#!/usr/bin/env python3
"""wake_gate.py — may this line wake the helm? the same table as send.sh, for writers that wake the arm themselves.

  wake_gate.py <source> <key> <message> [--severity MEDIUM] [--host <name>]

Prints the tier and the rule: `page<TAB>rule` (exit 0: the caller wakes as it always did) or `digest<TAB>rule` /
`off<TAB>rule` (exit 10: the caller does NOT wake; this door has already written the line to
state/alarms/digest-<date>.jsonl, so the morning digest carries it). A table that cannot be read never silences a
serious line (bin/notify/tiers.py). Exit 2: usage.
"""
# card:
#   id: wake-gate
#   does: ask the alarm table whether one line may wake the helm, and file it in the digest when it may not
#   when: a script writes to the wake queue itself (a lock ask, a receipt reminder) and must obey the alarm tiers
#   run: bin/notify/wake_gate.py <source> <key> "<message>"
#   effect: write
#   test: bin/notify/tests/test_wake_gate.sh
#   reason: lock asks and receipt reminders wrote straight to the arm's queue, past the tier table (plan 430)
# end card
from __future__ import annotations

import json
import os
import socket
import sys
import time

if __name__ == "__main__" and any(arg in ("-h", "--help") for arg in sys.argv[1:]):
    print(__doc__.strip())
    sys.exit(0)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tiers  # noqa: E402


def home() -> str:
    named = os.environ.get("YMIR_ALARM_HOME") or os.environ.get("YMIR_HOME")
    if named:
        return os.path.expanduser(named)
    try:
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ward", "garmr"))
        import common  # bin/ward/garmr/common.py — the one resolver of the home in Python

        return common.ymir_home()
    except Exception:  # noqa: BLE001
        return ""


def main(argv: list[str]) -> int:
    args, severity, host = [], "MEDIUM", socket.gethostname().split(".")[0]
    i = 0
    while i < len(argv):
        if argv[i] == "--severity" and i + 1 < len(argv):
            severity, i = argv[i + 1], i + 2
        elif argv[i] == "--host" and i + 1 < len(argv):
            host, i = argv[i + 1], i + 2
        else:
            args.append(argv[i])
            i += 1
    if len(args) != 3:
        print("usage: wake_gate.py <source> <key> <message> [--severity S] [--host H]", file=sys.stderr)
        return 2
    source, key, message = args
    where = home()
    got, rule, _ = tiers.tier(source, severity, key, message, host, where)
    if got == "page":
        print(f"page\t{rule}")
        return 0
    folder = os.path.join(where, "state", "alarms") if where else ""
    if folder:
        try:
            os.makedirs(folder, exist_ok=True)
            row = {"ts": int(time.time()), "host": host, "source": source, "severity": severity, "tier": got,
                   "rule": rule, "decision": "send", "group": key, "message": message[:500]}
            with open(os.path.join(folder, time.strftime("digest-%Y-%m-%d.jsonl")), "a", encoding="utf-8") as out:
                out.write(json.dumps(row, ensure_ascii=False) + "\n")
        except OSError as err:
            print(f"wake_gate: the digest row could not be written ({err})", file=sys.stderr)
    print(f"{got}\t{rule}")
    return 10


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
