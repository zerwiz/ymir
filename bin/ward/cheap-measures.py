#!/usr/bin/env python3
# card:
#   id: cheap-measures
#   name: The measures of the cheap updates
#   does: read the three numbers plan 429 can measure on this machine — wakes per hour (and their classes), judge runs per day, local-model steps — from the state's own ledgers
#   when: how many wakes an hour; how many judges ran; are the cheap steps going to the local model; measure plan 429
#   run: bin/ward/cheap-measures.py [--days N] [--json]
#   effect: read
#   test: bin/ward/tests/test_cheap_measures.py
#   reason: plan 429 names a measurement for every saving; without one the saving is a hope
# end card
"""cheap-measures.py — the numbers behind plan 429's measures, read from this machine's state, never guessed.

  wakes     wake queue lines per hour (the evening of 2026-12-14 ran 8-12 an hour) and per class; a `voice` line is a
            person speaking, so a routine alert in that class is a fault (P-0176)
  judges    judge records seated per day (`.reviewed/*.judged`), against PRs judged
  local     steps answered by the local model versus steps that fell back to the cloud (bin/model/cheap-step.py's
            ledger) and the local tokens they carried
  cloud     spend by model is NOT read here: it lives in the session store and the provider's own bill. The report
            says so rather than print a number it does not have.

Env: YMIR_STATE_DIR (default: the home's state). Exit: 0 read · 2 usage.
"""
# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('cheap-measures.py — card: id: cheap-measures name: The measures of the cheap updates does: read the three numbers plan 429 can measure on this machine — wakes…')
    raise SystemExit(0)
import json
import os
import re
import subprocess
import sys
import time
from collections import Counter
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
WAKE = re.compile(r"^(\d{4}-\d{2}-\d{2}) (\d{2}):\d{2}\b[^\t]*?(?:\tclass=(\w+))?\s*$")


def state_dir():
    d = os.environ.get("YMIR_STATE_DIR")
    if d:
        return Path(d)
    h = subprocess.run(["bash", "-c", f'. "{ROOT}/bin/vault/hoard-lib.sh" >/dev/null 2>&1; ymir_home_root H 2>/dev/null; printf %s "$H"'],
                       capture_output=True, text=True).stdout.strip()
    return Path(h) / "state" if h else None


def wakes(state, days):
    per_hour, classes = Counter(), Counter()
    cutoff = datetime.fromtimestamp(time.time() - days * 86400).strftime("%Y-%m-%d")
    try:
        lines = (state / ".wake-queue").read_text(errors="replace").splitlines()
    except OSError:
        lines = []
    for ln in lines:
        m = WAKE.match(ln)
        if not m or m.group(1) < cutoff:
            continue
        per_hour[f"{m.group(1)} {m.group(2)}h"] += 1
        classes[m.group(3) or "unclassed"] += 1
    peak = max(per_hour.values(), default=0)
    return {"lines": sum(per_hour.values()), "hours_seen": len(per_hour), "peak_per_hour": peak,
            "median_per_hour": sorted(per_hour.values())[len(per_hour) // 2] if per_hour else 0, "by_class": dict(classes)}


def judges(state, days):
    per_day = Counter()
    cutoff = time.time() - days * 86400
    for p in (state / ".reviewed").glob("*.judged") if (state / ".reviewed").is_dir() else []:
        try:
            mt = p.stat().st_mtime
        except OSError:
            continue
        if mt >= cutoff:
            per_day[datetime.fromtimestamp(mt).strftime("%Y-%m-%d")] += 1
    return {"judge_runs": sum(per_day.values()), "per_day": dict(sorted(per_day.items())),
            "peak_per_day": max(per_day.values(), default=0)}


def local(state, days):
    rows, cutoff = [], time.time() - days * 86400
    try:
        rows = [json.loads(l) for l in (state / "cheap-steps.jsonl").read_text().splitlines() if l.strip()]
    except (OSError, ValueError):
        pass
    rows = [r for r in rows if r.get("ts", 0) >= cutoff]
    ok = [r for r in rows if r.get("ok")]
    return {"steps": len(rows), "answered_locally": len(ok), "fell_back_to_cloud": len(rows) - len(ok),
            "local_share": round(len(ok) / len(rows), 3) if rows else None,
            "by_task": dict(Counter(r.get("task") for r in ok)),
            "local_tokens": sum((r.get("prompt_tokens") or 0) + (r.get("completion_tokens") or 0) for r in ok)}


def main(argv):
    days, as_json, rest = 1, False, list(argv)
    while rest:
        a = rest.pop(0)
        if a == "--json":
            as_json = True
        elif a == "--days" and rest and rest[0].isdigit():
            days = max(1, int(rest.pop(0)))
        else:
            print("usage: cheap-measures.py [--days N] [--json]", file=sys.stderr)
            return 2
    st = state_dir()
    if not st or not st.is_dir():
        print("cheap-measures: the state directory is unresolved", file=sys.stderr)
        return 2
    doc = {"days": days, "wakes": wakes(st, days), "judges": judges(st, days), "local": local(st, days),
           "cloud_spend_by_model": "not read here — the session store and the provider's bill carry it"}
    if as_json:
        print(json.dumps(doc, indent=2))
        return 0
    w, j, l = doc["wakes"], doc["judges"], doc["local"]
    print(f"cheap-measures[{days}d]")
    print(f"  wakes   {w['lines']} lines · peak {w['peak_per_hour']}/h · median {w['median_per_hour']}/h · classes {w['by_class']}")
    print(f"  judges  {j['judge_runs']} runs · peak {j['peak_per_day']}/day")
    share = "n/a" if l["local_share"] is None else f"{int(l['local_share'] * 100)}%"
    print(f"  local   {l['steps']} steps · {l['answered_locally']} answered locally ({share}) · {l['local_tokens']} local tokens")
    print(f"  cloud   {doc['cloud_spend_by_model']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
