#!/usr/bin/env python3
"""eir_contract.py — Eir's contract for every owed surface (plan 444).

An owed surface is not a dead end: it must have ONE of
  * an unattended mend (a `safe` surface with a `f_<name>` and no unmet package),
  * a named human decision (a row in the decisions ledger matching the surface),
  * a `declared_off` for this machine (`$YMIR_HOME/config/machines/<machine>/surfaces.yaml`).

`check --contract` names every owed surface that has none of the three. A surface owed for more than 24
hours with no ledger row opens one automatically, with the recommended answer filled in. The decision is
asked only once (`bin/agents/decision.sh ask`). Nothing here names a machine or a person (RULES/04).

Input (stdin or --owed-file): one TAB-separated row per owed surface:
  surface<TAB>risk<TAB>mend_ready(0|1)<TAB>owed_since(ISO)<TAB>action

Exit: 0 every owed surface has a route (or a new decision was opened for it) · 1 at least one has none.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent


def now() -> datetime:
    at = os.environ.get("EIR_NOW")
    return datetime.fromisoformat(at.replace("Z", "+00:00")) if at else datetime.now(timezone.utc)


def machine_name() -> str:
    return (os.environ.get("YMIR_EIR_MACHINE") or os.environ.get("YMIR_HOST")
            or os.uname().nodename.split(".")[0]).lower()


def declared_off(home: Path, machine: str) -> set[str]:
    out: set[str] = set()
    for name in ("surfaces.yaml", "declared-off.yaml"):
        p = home / "config" / "machines" / machine / name
        if not p.is_file():
            continue
        try:
            import yaml
            doc = yaml.safe_load(p.read_text(encoding="utf-8")) or {}
        except Exception:
            doc = {}
            for raw in p.read_text(encoding="utf-8", errors="replace").splitlines():
                line = raw.strip()
                if line.startswith("- ") and not line.startswith("#"):
                    out.add(line[2:].strip().strip("\"'"))
            continue
        val = doc.get("declared_off")
        if isinstance(val, dict):
            out.update(str(k) for k, v in val.items() if v is not False and v is not None)
        elif isinstance(val, list):
            for item in val:
                if isinstance(item, str):
                    out.add(item.strip())
                elif isinstance(item, dict):
                    n = item.get("surface") or item.get("name")
                    if n:
                        out.add(str(n).strip())
    return out


def decisions(state: Path) -> list[dict]:
    rows: list[dict] = []
    for folder in (state, state / "decisions"):
        if not folder.is_dir():
            continue
        for p in sorted(folder.glob("D-*.decision")):
            d = {"id": p.stem, "status": "open", "questions": [], "surfaces": []}
            try:
                lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
            except OSError:
                continue
            for line in lines:
                try:
                    e = json.loads(line)
                except ValueError:
                    continue
                kind = e.get("event", "")
                if kind == "asked":
                    d["questions"].append(str(e.get("question", "")))
                    if e.get("surface"):
                        d["surfaces"].append(str(e["surface"]))
                elif kind == "joined":
                    d["questions"].append(str(e.get("question", "")))
                elif kind == "answered":
                    d["status"] = "answered"
                    d["answer"] = e.get("answer", "")
                elif isinstance(e.get("surfaces"), list):
                    d["surfaces"] += [str(x) for x in e["surfaces"]]
            rows.append(d)
    return rows


def decision_for(surface: str, rows: list[dict]) -> dict | None:
    pat = re.compile(rf"(?<![A-Za-z0-9_]){re.escape(surface)}(?![A-Za-z0-9_])")
    for d in rows:
        if surface in d.get("surfaces", []):
            return d
        if any(pat.search(q) for q in d.get("questions", [])):
            return d
    return None


def ask(state: Path, home: Path, surface: str, risk: str, action: str) -> tuple[str, str]:
    """Open one decision (or join an existing twin); returns (id, statusline)."""
    if risk == "never":
        question = f"owes on this machine: {surface} has no unattended mend and is not declared off — report it only or declare it off?"
        question = f"{surface} {question}"
        recommend = action or "Keep it reported only, or declare it off for this machine."
    else:
        question = f"{surface} has been owed for over 24 hours on this machine — how should it be mended or switched off?"
        recommend = action or f"Run the named mend for {surface}, then re-check Eir."
    why = "Eir's contract: an owed surface with no unattended mend needs a named human decision (plan 444)."
    env = {**os.environ, "DECISION_STATE": str(state), "YMIR_STATE_DIR": str(state),
           "DECISION_HOME": str(home), "YMIR_HOME": str(home),
           "DECISION_HOME_STATE": str(state)}
    if os.environ.get("YMIR_EIR_TEST") == "1":
        # decision.py runs its notifier through bash: a tiny no-op script, never /bin/true (a binary)
        quiet = state / ".eir-no-notify.sh"
        try:
            state.mkdir(parents=True, exist_ok=True)
            quiet.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            quiet.chmod(0o755)
            env["DECISION_NOTIFY_DOOR"] = str(quiet)
        except OSError:
            pass
    cmd = ["bash", str(HERE / "decision.sh"), "ask", question,
           "--recommend", recommend, "--why", why, "--kind", "product",
           "--change-if", "the operator answers differently or declares the surface off for this machine",
           "--by", "eir"]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=60, env=env)
    except (OSError, subprocess.SubprocessError) as e:
        return "", f"could not open a decision: {e}"
    first = (r.stdout or r.stderr or "").strip().splitlines()
    line = first[0] if first else ""
    m = re.match(r"^(D-\d{4,})\b", line)
    if m:
        return m.group(1), ("opened " if r.returncode == 4 else "existing ") + m.group(1)
    return "", f"could not open a decision (rc={r.returncode}): {line[:160]}"


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--owed-file", default="")
    ap.add_argument("--home", default=os.environ.get("YMIR_HOME", ""))
    ap.add_argument("--state", default=os.environ.get("DECISION_STATE") or os.environ.get("YMIR_STATE_DIR") or "")
    ap.add_argument("--machine", default=machine_name())
    ap.add_argument("--now", default="")
    ap.add_argument("--open-ask", action="store_true")
    a = ap.parse_args(argv)
    home = Path(a.home) if a.home else Path("/nonexistent")
    state = Path(a.state) if a.state else home / "state"
    if a.now:
        os.environ["EIR_NOW"] = a.now
    raw = Path(a.owed_file).read_text(encoding="utf-8") if a.owed_file else sys.stdin.read()
    owed = []
    for ln in raw.splitlines():
        if not ln.strip():
            continue
        f = ln.split("\t")
        while len(f) < 5:
            f.append("")
        owed.append({"surface": f[0].strip(), "risk": f[1].strip(), "mend_ready": f[2].strip() == "1",
                     "since": f[3].strip(), "action": f[4].strip()})
    off = declared_off(home, a.machine)
    ledger = decisions(state)
    at = now()
    unowned: list[tuple[str, str, str, str]] = []
    opened = 0
    for r in owed:
        s = r["surface"]
        if r["mend_ready"]:
            continue
        if s in off:
            continue
        d = decision_for(s, ledger)
        if d:
            continue
        note = "no route yet"
        if a.open_ask and r["since"]:
            try:
                since = datetime.fromisoformat(r["since"].replace("Z", "+00:00"))
                if (at - since).total_seconds() >= 24 * 3600:
                    ident, note = ask(state, home, s, r["risk"], r["action"])
                    if ident:
                        opened += 1
                        ledger.append({"id": ident, "status": "open", "questions": [s], "surfaces": [s]})
                        continue
            except ValueError:
                pass
        why = ("the safe mend needs a package" if r["action"].startswith("npm")
               or r["action"].startswith("bin/pi/hnoss") else "no unattended mend")
        if r["risk"] != "safe":
            why = f"risk {r['risk']} is not mended unattended"
        reason = f"{why}, no decision, not declared off"
        unowned.append((s, r["risk"], reason, r["action"] or note))
    print(f"contract[1]{{owed,unowned,opened}}:")
    print(f'  "{len(owed)}","{len(unowned)}","{opened}"')
    if unowned:
        print(f"contract_unowned[{len(unowned)}]{{surface,risk,reason,action}}:")
        for s, risk, reason, action in unowned:
            cells = [s, risk, reason, action]
            print("  " + ",".join('"' + c.replace('"', "'") + '"' for c in cells))
        print(f"contract: {len(unowned)} owed surface(s) has no route — add a mend, a decision or declared_off for this machine")
        return 1
    print(f"contract: ok — every owed surface has a route{(' (' + str(opened) + ' decision(s) opened)') if opened else ''}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
