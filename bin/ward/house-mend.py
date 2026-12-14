#!/usr/bin/env python3
"""house-mend.py — Eir's restart and the Nornir's reap for the house's containers (plan 337).

  house-mend.py mend [--dry-run]   restart an OWNED container that is unhealthy or DNS-broken, once an
                                   hour; release an owned dead one
  house-mend.py reap [--dry-run]   remove exited containers MARKED reapable (ymir.reap=true, or Vexa's
                                   runtime.managed=true) and older than house.reap_after_hours

Never a volume, never an image, never an unmarked or unowned container. While a call is live on the
desk nothing is restarted. A restart that does not mend is written to <state>/garmr/mend.jsonl, which
the hound raises: Eir never notifies on her own.

Exit: 0 done · 1 something could not be mended · 2 usage.
"""
# card:
#   id: house-mend
#   does: restart an owned broken container once an hour, release dead ones, and reap exited containers marked reapable
#   when: a house container is unhealthy or cannot resolve its siblings; finished bots pile up
#   run: bin/ward/house-mend.py mend|reap [--dry-run]
#   effect: read, write
#   test: bin/ward/tests/test_house_probe.sh
#   reason: house-probe only reads; this is the one hand that acts on its findings, kept apart so the watcher stays read-only (plan 337)
# end card
from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import house_probe as hp  # noqa: E402

BROKEN = ("container_unhealthy", "container_dns")


def desk_busy() -> bool:
    door = os.environ.get("YMIR_IN_CALL") or os.path.join(HERE, "..", "desk", "in-call.sh")
    try:
        r = subprocess.run([door, "holder"], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return True  # a desk that cannot be asked is not free
    return bool(r.stdout.strip())


def _state() -> str:
    path = hp.common.state_dir()
    os.makedirs(path, exist_ok=True)
    return path


def still_broken(name: str) -> bool:
    return any(r["kind"] in BROKEN and r["target"] == name
               for r in hp.container_findings(hp.settings()))


def mend(dry: bool) -> int:
    if not dry and desk_busy():
        print("house-mend: the desk is in a call — nothing restarted")
        return 0
    marks_path = os.path.join(_state(), "restarts.json")
    try:
        with open(marks_path) as handle:
            marks = json.load(handle)
    except (OSError, ValueError):
        marks = {}
    failed, restarted = 0, []
    for row in hp.container_findings(hp.settings()):
        name = row["target"]
        if row["kind"] not in BROKEN or not row["owned"] or name in restarted:
            continue
        if time.time() - marks.get(name, 0) < 3600:
            print(f"house-mend: {name} was restarted within the hour — left as it is")
            failed = 1
            continue
        if dry:
            print(f"house-mend: would restart {name} ({row['detail']})")
            continue
        marks[name] = time.time()
        rc, _ = hp.docker(["restart", name], timeout=120)
        print(f"house-mend: restarted {name} ({row['detail']})" if rc == 0
              else f"house-mend: restart of {name} failed")
        restarted.append(name)
    if restarted:
        time.sleep(float(os.environ.get("HOUSE_MEND_WAIT", "60")))
        for name in restarted:
            if still_broken(name):
                failed = 1
                with open(os.path.join(_state(), "mend.jsonl"), "a") as handle:
                    handle.write(json.dumps({"ts": hp.common.now_iso(), "sense": "house", "kind": "mend_failed",
                                             "target": name, "detail": "still broken after a restart"}) + "\n")
                print(f"house-mend: {name} is still broken — recorded for the hound")
    if not dry:
        with open(marks_path, "w") as handle:
            json.dump(marks, handle)
    for box in hp.list_containers() or []:
        if box["status"] == "dead" and hp.owned(box):
            if dry:
                print(f"house-mend: would release the dead {box['name']}")
            elif hp.docker(["rm", "-f", box["name"]], timeout=60)[0] == 0:
                print(f"house-mend: released the dead {box['name']}")
            else:
                failed = 1
                print(f"house-mend: {box['name']} is dead and will not go — restart Docker in a quiet hour")
    return failed


def _age_hours(stamp: str) -> float:
    try:
        when = datetime.strptime(stamp[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)
    except ValueError:
        return 0.0
    return (datetime.now(timezone.utc) - when).total_seconds() / 3600


def reap(dry: bool) -> int:
    after = hp.settings()["reap_after_hours"]
    boxes = hp.list_containers()
    if boxes is None:
        return 0
    failed = 0
    for box in boxes:
        marked = "true" in (box["labels"].get("ymir.reap"), box["labels"].get("runtime.managed"))
        if box["status"] != "exited" or not marked or _age_hours(box.get("finished", "")) < after:
            continue
        if dry:
            print(f"house-mend: would reap {box['name']}")
        elif hp.docker(["rm", box["name"]], timeout=60)[0] == 0:
            print(f"house-mend: reaped {box['name']}")
        else:
            failed = 1
            print(f"house-mend: {box['name']} could not be removed")
    return failed


def main(argv: list[str]) -> int:
    if argv[:1] in (["-h"], ["--help"]):
        print(__doc__)
        return 0
    if not argv or argv[0] not in ("mend", "reap") or argv[1:] not in ([], ["--dry-run"]):
        print("house-mend: help: house-mend.py mend|reap [--dry-run]", file=sys.stderr)
        return 2
    return (mend if argv[0] == "mend" else reap)(bool(argv[1:]))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
