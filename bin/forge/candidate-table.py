#!/usr/bin/env python3
# card:
#   id: candidate-table
#   name: The candidate's per-machine table
#   does: gather each machine's RULES/59 row into the one table a pull request body carries, one row per machine and one column per app, and refuse to call the candidate proven while a machine or an app is missing or red
#   when: open the one PR of a candidate; the per-machine table; every machine proved the candidate; a judge refuses a PR with no table
#   run: bin/forge/candidate-table.py --head <sha> --expect heart,heimdall rows/*.json
#   effect: read
#   test: bin/forge/tests/test_candidate_table.py
#   reason: plan 429 law 1 and RULES/59 — one PR opens only when every machine's row is green, and the table is how a judge sees it
# end card
"""candidate-table.py — the per-machine table of a candidate (RULES/59, plan 429).

Each machine sends one JSON row (RULES/59 step 4):
  {"machine": "heimdall", "head": "<sha>", "release": "<sha>", "units": "0 failed", "eir": "pass",
   "contracts": "0 red", "tests": "pass", "apps_check": "pass",
   "apps": {"smidja": "pass", "rodd": "pass", "bilskirnir": "n/a"},
   "commands": {"contracts": "bin/ward/contracts.sh check", ...}, "state": "ok|FAIL|unreachable",
   "why": "<for unreachable or FAIL>"}

  candidate-table.py --head <sha> --expect m1,m2,... [--apps a,b,...] <row.json>...   → markdown table on stdout
Exit: 0 every expected machine answered at this head and every cell passes (an app a machine does not carry is
`n/a`, never blank) · 1 the candidate is NOT proven (the table still prints, each gap named) · 2 usage.

A machine nobody could reach is a named row (`unreachable`), never a skipped one — and it still blocks, because
nothing lands that was not built, flipped and tested on the real machines. A row for another head is stale.
"""
# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print("candidate-table.py — card: id: candidate-table name: The candidate's per-machine table does: gather each machine's RULES/59 row into the one table a pull reque…")
    raise SystemExit(0)
import json
import sys
from pathlib import Path

PASS = {"pass", "ok", "green", "0 red", "0 failed", "n/a", "updated", "current"}
FIELDS = ["release", "units", "eir", "contracts", "tests", "apps_check"]
INFO = {"release"}   # a commit, not a verdict: it must be there, it is not pass or fail
OK_STATE = {"ok", "pass", "green", ""}


def cell_ok(v):
    v = str(v).strip().lower()
    return v in PASS or v.startswith(("pass", "ok", "0 red", "0 failed", "green", "current", "updated"))


def build(head, expect, apps_wanted, rows):
    by_machine, problems = {}, []
    for r in rows:
        by_machine[str(r.get("machine", ""))] = r
    machines = expect or sorted(by_machine)
    apps = list(apps_wanted)
    for r in by_machine.values():
        for a in (r.get("apps") or {}):
            if a not in apps:
                apps.append(a)
    head_ok = lambda r: str(r.get("head", ""))[:12] == head[:12] and bool(head)
    out = ["| machine | head | " + " | ".join(FIELDS) + " | " + " | ".join(apps) + " |",
           "|---|---|" + "---|" * (len(FIELDS) + len(apps))]
    for m in machines:
        r = by_machine.get(m)
        if r is None:
            problems.append(f"{m}: no row — a machine that cannot be reached is a named `unreachable` row, never a skipped one")
            out.append(f"| {m} | — | " + " | ".join(["**no row**"] * (len(FIELDS) + len(apps))) + " |")
            continue
        if str(r.get("state", "ok")) == "unreachable":
            problems.append(f"{m}: unreachable — {r.get('why', 'no reason given')}")
            out.append(f"| {m} | — | " + " | ".join(["unreachable"] * (len(FIELDS) + len(apps))) + " |")
            continue
        if not head_ok(r):
            problems.append(f"{m}: its row is for {str(r.get('head', ''))[:12] or 'no head'}, not the candidate {head[:12]} — stale")
        state = str(r.get("state", "ok")).strip()
        if state.lower() not in OK_STATE:
            why = str(r.get("why", "") or "").strip()
            problems.append(f"{m}: state is `{state}`" + (f" — {why}" if why else ""))
        cells = []
        for f in FIELDS:
            v = r.get(f)
            if v is None or str(v).strip() == "":
                problems.append(f"{m}: `{f}` is blank")
                cells.append("**blank**")
            else:
                good = f in INFO or cell_ok(v)
                if not good:
                    problems.append(f"{m}: {f} is `{v}`")
                cells.append(str(v) if good else f"**{v}**")
        for a in apps:
            v = (r.get("apps") or {}).get(a)
            if v is None or str(v).strip() == "":
                problems.append(f"{m}: app `{a}` has no answer (say `n/a` where the machine does not carry it)")
                cells.append("**blank**")
            else:
                if not cell_ok(v):
                    problems.append(f"{m}: app {a} is `{v}`")
                cells.append(str(v) if cell_ok(v) else f"**{v}**")
        out.append(f"| {m} | {str(r.get('head', ''))[:12]} | " + " | ".join(cells) + " |")
    return "\n".join(out), problems


def main(argv):
    head, expect, apps, files, rest = "", [], [], [], list(argv)
    while rest:
        a = rest.pop(0)
        if a == "--head" and rest:
            head = rest.pop(0)
        elif a == "--expect" and rest:
            expect = [x for x in rest.pop(0).split(",") if x]
        elif a == "--apps" and rest:
            apps = [x for x in rest.pop(0).split(",") if x]
        elif a.startswith("--"):
            print(__doc__, file=sys.stderr)
            return 2
        else:
            files.append(a)
    if not head or not files:
        print("usage: candidate-table.py --head <sha> [--expect m1,m2] [--apps a,b] <row.json>...", file=sys.stderr)
        return 2
    rows = []
    for f in files:
        try:
            d = json.loads(Path(f).read_text())
        except (OSError, ValueError) as e:
            print(f"candidate-table: {f} unreadable ({type(e).__name__})", file=sys.stderr)
            return 2
        rows.extend(d if isinstance(d, list) else [d])
    table, problems = build(head, expect, apps, rows)
    print(table)
    if problems:
        print("\nNOT PROVEN — the one PR does not open yet:")
        for p in problems:
            print(f"- {p}")
        return 1
    print(f"\nProven on every machine at {head[:12]} — the one PR may open (RULES/59).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
