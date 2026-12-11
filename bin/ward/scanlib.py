#!/usr/bin/env python3
"""scanlib.py — what the three scans share (plan 259 §15.8): the home, the seat, one finding's shape, the fleet road.

The scans are views. Each reads what the house already measures and answers one JSON document per seat:

    {"scan": "<name>", "seat": "<seat>", "measured_at": "<UTC ISO>", "sources": [Source], "findings": [Finding]}

    Source  {"id", "state": live|cached|down|not-set, "age_s": int|null, "why": str, "road": str}
    Finding {"severity": CRITICAL|HIGH|MEDIUM|LOW|INFO, "source", "what", "where", "detail", "remedy", "mend", "look"}

`mend` is the command that mends the finding, or "" when mending is a decision with no single command; `look` is the
command that looks closer. Nothing here runs either. A source that could not be read is `down` with the road named,
never an empty list that reads as "nothing found".

Test seams: YMIR_HOME, YMIR_SEAT, SCAN_NOW (epoch seconds), SCAN_FLEET_JSON (a fleet registry file), SCAN_SSH (the
ssh command).
"""
from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
SEVERITIES = ("CRITICAL", "HIGH", "MEDIUM", "LOW", "INFO")


def home() -> Path | None:
    """The home, from the one resolver (bin/ward/garmr/common.py asks bin/vault/hoard-lib.sh)."""
    if os.environ.get("YMIR_HOME"):
        return Path(os.path.expanduser(os.environ["YMIR_HOME"]))
    try:
        sys.path.insert(0, str(HERE / "garmr"))
        import common  # type: ignore

        got = common.ymir_home()
        return Path(got) if got else None
    except Exception:  # noqa: BLE001 — a missing resolver is "no home", which every source then says
        return None
    finally:
        if sys.path and sys.path[0] == str(HERE / "garmr"):
            sys.path.pop(0)


def seat() -> str:
    return os.environ.get("YMIR_SEAT") or socket.gethostname().split(".")[0]


def now() -> float:
    return float(os.environ.get("SCAN_NOW") or time.time())


def iso(ts: float) -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))


def source(sid: str, state: str, road: str, why: str = "", age_s: float | None = None) -> dict:
    return {"id": sid, "state": state, "road": road, "why": why,
            "age_s": None if age_s is None else max(0, int(age_s))}


def finding(severity: str, src: str, what: str, where: str = "", detail: str = "", remedy: str = "",
            mend: str = "", look: str = "") -> dict:
    sev = severity.upper()
    return {"severity": sev if sev in SEVERITIES else "INFO", "source": src, "what": what, "where": where,
            "detail": detail, "remedy": remedy, "mend": mend, "look": look}


def run(args: list[str], timeout: int = 60, env: dict | None = None) -> tuple[int, str]:
    """(exit code, stdout). A command that cannot start answers 127; one that hangs answers 124."""
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=timeout, cwd=str(ROOT),
                           env={**os.environ, **(env or {})})
        return p.returncode, p.stdout
    except subprocess.TimeoutExpired:
        return 124, ""
    except OSError:
        return 127, ""


def document(scan: str, sources: list[dict], findings: list[dict], **extra) -> dict:
    order = {s: i for i, s in enumerate(SEVERITIES)}
    findings.sort(key=lambda f: order.get(f["severity"], 9))
    counts = {s: sum(1 for f in findings if f["severity"] == s) for s in SEVERITIES}
    return {"scan": scan, "seat": seat(), "measured_at": iso(now()), "counts": counts,
            "sources": sources, "findings": findings, **extra}


def fleet_hosts() -> dict:
    path = os.environ.get("SCAN_FLEET_JSON")
    if not path:
        h = home()
        path = str(h / "hodd" / "data" / "fleet.json") if h else ""
    try:
        return json.loads(Path(path).read_text(encoding="utf-8")).get("hosts") or {}
    except (OSError, ValueError):
        return {}


def fleet(script: str, args: list[str]) -> list[dict]:
    """Ask every other seat for the same scan, over the road the session scanner uses (ssh, the tailnet name).

    A seat that does not answer is still a row: its document says `down` and names the road, never "nothing found".
    """
    here, out = seat(), []
    ssh = (os.environ.get("SCAN_SSH") or "ssh").split()
    tail = " ".join(args)
    remote = ("bash -lc 'for d in ~/ymir-runtime ~/ymir; do [ -x $d/" + script + " ] && exec $d/" + script + " "
              + tail + "; done; exit 127'")
    for name, h in sorted(fleet_hosts().items()):
        if name == here or h.get("state") == "dark":
            continue
        target = f"{h['user']}@{h['tailnet']}" if h.get("user") and h.get("tailnet") else name
        rc, text = run([*ssh, "-o", "BatchMode=yes", "-o", "ConnectTimeout=6", target, remote], timeout=90)
        try:
            doc = json.loads(text) if text.strip() else None
        except ValueError:
            doc = None
        if isinstance(doc, dict) and "findings" in doc:
            doc["seat"] = name
            out.append(doc)
            continue
        why = {127: f"the seat's runtime has no {script} (an older pin)", 124: "the seat did not answer in 90 s",
               255: "ssh could not reach the seat"}.get(rc, f"the seat answered exit {rc} with no reading")
        out.append({"seat": name, "measured_at": iso(now()), "counts": {}, "findings": [],
                    "sources": [source("seat", "down", f"ssh {target} {script}", why)]})
    return out


def emit(doc: dict, as_json: bool) -> None:
    if as_json:
        print(json.dumps(doc, ensure_ascii=False))
        return
    docs = [doc, *doc.get("fleet", [])]
    for d in docs:
        print(f"{doc['scan']} · {d['seat']} · {d['measured_at']}")
        for s in d.get("sources", []):
            age = "" if s.get("age_s") is None else f" ({s['age_s'] // 60} min old)"
            print(f"  source {s['id']}: {s['state']}{age}{' — ' + s['why'] if s.get('why') else ''}")
        for f in d.get("findings", []):
            print(f"  {f['severity']:<8} {f['what']}{' · ' + f['where'] if f['where'] else ''}")
            if f.get("mend"):
                print(f"           mend: {f['mend']}")
            if f.get("look"):
                print(f"           look: {f['look']}")
        if not d.get("findings"):
            print("  nothing found by the sources that answered")
