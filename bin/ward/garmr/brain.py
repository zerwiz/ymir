#!/usr/bin/env python3
"""brain.py — the hound's judgement: read findings, apply the rules, speak, record.

    brain.py --once          # one pass over the findings since the last offset (the timer)
    brain.py --follow        # watch
    brain.py --file F --once # judge a fixture (tests)
    brain.py --dry-run       # say what it WOULD do, write nothing

Nothing here is a model call except the ladder, and the ladder is only climbed at or
above `escalate.on` and only for a finding the rules did not suppress. A finding older than
`alert.speak_within_minutes` is judged into the record and never spoken: a backlog is history,
not an alarm.
The alert is always the template: "CRITICAL: curl (pid 1234, uid 1000) opened protected <sensitive:…> at …".
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import rules  # noqa: E402

MAX_SEEN = 5000


def _paths(cfg: dict) -> tuple[str, str, str]:
    state = common.state_dir()
    return (cfg["hound"]["findings"],
            os.path.join(state, "offset"),
            os.path.join(state, "judged.jsonl"))


def _load_offset(path: str) -> tuple[int | None, int]:
    """(inode, offset) of the last pass. A bare integer is the old format: inode unknown."""
    try:
        with open(path) as handle:
            text = handle.read().strip()
    except Exception:
        return None, 0
    if not text:
        return None, 0
    if text.startswith("{"):
        try:
            data = json.loads(text)
            ino = data.get("inode")
            return (int(ino) if ino is not None else None), int(data.get("offset", 0) or 0)
        except (ValueError, TypeError, AttributeError):
            return None, 0
    try:
        return None, int(text)
    except ValueError:
        return None, 0


def _save_offset(path: str, value: int, inode: int | None = None) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as handle:
        handle.write(json.dumps({"inode": inode, "offset": int(value)}))
    os.replace(tmp, path)


def _rotated_with_inode(path: str, inode: int) -> str | None:
    """The rotated sibling that still carries `inode` (common.rotate MOVES, so the inode survives)."""
    directory = os.path.dirname(path) or "."
    stem = os.path.basename(path)
    prefix = stem[:-6] if stem.endswith(".jsonl") else stem
    try:
        names = os.listdir(directory)
    except OSError:
        return None
    for name in names:
        if name == stem or not name.startswith(prefix):
            continue
        full = os.path.join(directory, name)
        try:
            if os.stat(full).st_ino == inode:
                return full
        except OSError:
            continue
    return None


def _read_lines(path: str, start: int, limit: int) -> tuple[list[dict], int, int]:
    """Complete lines from `start`, at most `limit` of them (0 = no cap).

    Returns (rows, the offset after the last COMPLETE line consumed, lines consumed). A line the
    hound is still writing (no newline yet) is left for the next pass, never half-judged."""
    rows: list[dict] = []
    consumed = 0
    with open(path, "rb") as handle:
        handle.seek(start)
        end = start
        for raw in handle:
            if not raw.endswith(b"\n"):
                break
            if limit and consumed >= limit:
                break
            end += len(raw)
            consumed += 1
            line = raw.strip()
            if not line:
                continue
            try:
                rows.append(json.loads(line))
            except ValueError:
                continue
    return rows, end, consumed


def read_new(source: str, offset_path: str, limit: int = 0) -> tuple[list[dict], int, int]:
    """Every finding written since the last pass, across a rotation.

    The fault this answers (plan 98, measured 2026-12-14): the offset was a bare byte count into
    `findings.jsonl`. When the hound rotated the file at `max_bytes` (common.rotate moves it aside
    and starts a new one), the saved offset pointed past the end of the NEW, smaller file; the
    brain seeked there, read nothing, saved the same offset, and judged nothing again — and since
    the new file is itself rotated at the same cap, it never grew past the offset. Every HIGH
    finding after the first rotation went unsaid.

    Now the offset carries the file's inode. A different inode means the file was rotated: the
    rest of the old file (found by its inode among the rotated siblings) is read first, then the
    new file from byte 0. An offset past the end of the file (the old bare-integer format, or a
    file replaced in place) starts the live file again from 0.

    Returns (rows, inode, offset) — what to save once the rows are judged."""
    st = os.stat(source)
    inode, offset = _load_offset(offset_path)
    rows: list[dict] = []
    if inode is not None and inode != st.st_ino:
        old = _rotated_with_inode(source, inode)
        if old:
            tail, end, consumed = _read_lines(old, offset, limit)
            rows.extend(tail)
            if limit and consumed >= limit:
                return rows, inode, end  # a bounded pass: finish the old file next time
            if limit:
                limit -= consumed
        offset = 0
    elif offset > st.st_size:
        offset = 0
    fresh, end, _ = _read_lines(source, offset, limit)
    rows.extend(fresh)
    return rows, st.st_ino, end


def _door(line: str, severity: str, source: str = "garmr", key: str = "") -> dict | None:
    """Say it through the ONE door (plan 100): Runes, the arm, desktop, pocket, Telegram."""
    door = os.path.join(common.repo_root(), "bin", "notify", "send.sh")
    if not os.path.isfile(door):
        return None
    args = ["bash", door, "--source", source, "--severity", severity, "--message", line]
    if key:
        args += ["--key", key]
    try:
        proc = subprocess.run(args, capture_output=True, text=True, timeout=40)
        for row in (proc.stdout or "").splitlines():
            # every decision means the door answered; a held-back line is not an absent door
            if row.strip().startswith(('"send"', '"duplicate"', '"silenced"', '"collapsed"')):
                return {"door": row.strip()}
    except Exception:
        return None
    return None


def _event(verdict: dict, finding: dict) -> None:
    """One row in the events store (plan 333). Best-effort: the store never blocks a verdict."""
    door = os.path.join(common.repo_root(), "bin", "records", "events-append.sh")
    if not os.path.isfile(door):
        return
    keep = ("ts", "kind", "comm", "pid", "target", "peer", "addr")
    try:
        subprocess.run(
            ["bash", door, "--source", "garmr", "--kind", "finding",
             "--severity", str(verdict["severity"]), "--subject", str(verdict["line"])[:200],
             "--key", f"garmr:{verdict['title']}:{finding.get('pid', '')}:{str(finding.get('ts', ''))[:10]}",
             "--body", common.emit({k: finding[k] for k in keep if finding.get(k) is not None})[:4000]],
            capture_output=True, timeout=10)
    except Exception:
        pass


def _speak(line: str, cfg: dict) -> None:
    if not cfg.get("alert", {}).get("desktop", True):
        return
    script = os.path.join(common.repo_root(), "bin", "time", "snotra", "ymir-say.sh")
    if not os.path.isfile(script):
        return
    try:
        subprocess.run(["bash", script, line[:240]], timeout=15, check=False,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def _rune(line: str, cfg: dict) -> None:
    script = os.path.join(common.repo_root(), "bin", "records", "runes-append.sh")
    if not os.path.isfile(script):
        return
    try:
        subprocess.run(["bash", script, "garmr", line[:400]], timeout=20, check=False,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def _phone(line: str, severity: str, cfg: dict) -> dict | None:
    """The bark reaches the pocket (plan 99 P0). Never blocks the desktop alert."""
    phone = ((cfg.get("alert", {}) or {}).get("phone") or "none").lower()
    if phone in ("", "none"):
        return None
    threshold = rules.ORDER.get(str((cfg.get("alert", {}) or {}).get("phone_at", "high")).upper(), 2)
    if rules.ORDER.get(severity, 0) < threshold:
        return None
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "notify.py")
    try:
        proc = subprocess.run([sys.executable, script, "--severity", severity, "--line", line],
                              capture_output=True, text=True, timeout=20)
        for row in (proc.stdout or "").splitlines():
            if row.strip().startswith("{"):
                return json.loads(row)
    except Exception:
        return None
    return None


def _escalate(finding: dict, severity: str, context: list[dict], cfg: dict) -> dict | None:
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "escalate.py")
    try:
        proc = subprocess.run(
            [sys.executable, script, "--finding", json.dumps(finding), "--severity", severity],
            capture_output=True, text=True, timeout=240)
    except Exception:
        return None
    for line in (proc.stdout or "").splitlines():
        if line.strip().startswith("{"):
            try:
                return json.loads(line)
            except ValueError:
                continue
    return None


def paused() -> bool:
    """Paused is ROOT's word: the marker lives in the hound's own state, so a
    process running as the operator cannot silence the judgement."""
    return common.is_off()


def _is_backlog(finding: dict, cfg: dict, now: float) -> bool:
    """Older than the speaking window. A time that cannot be read counts as new: never go silent on a doubt."""
    minutes = float((cfg.get("alert", {}) or {}).get("speak_within_minutes", 15) or 0)
    if minutes <= 0:
        return False
    try:
        seen_at = datetime.strptime(str(finding.get("ts")), "%Y-%m-%dT%H:%M:%S%z").timestamp()
    except ValueError:
        return False
    return now - seen_at > minutes * 60


def alert_key(verdict: dict, finding: dict) -> str:
    """One group per program and target, never per process (plan 430): a pid made a new group for every chmod,
    so no silence held."""
    program = str(finding.get("comm") or "").strip()
    if program in ("", "?"):
        program = str(finding.get("exe") or "").rsplit("/", 1)[-1]
    what = finding.get("target") or finding.get("addr") or finding.get("peer") or ""
    return f"garmr:{verdict['title']}:{program}:{what}"


def judge(rows: list[dict], cfg: dict, dry_run: bool = False,
          max_escalations: int = 1, escalate_ok: bool = True, live: bool = False) -> list[dict]:
    threshold = rules.ORDER.get(str(cfg.get("escalate", {}).get("on", "high")).upper(), 2)
    budget = max_escalations
    out = []
    context: list[dict] = []
    now = time.time()  # one clock for the pass, so a slow pass does not age its own findings out
    for finding in rows:
        verdict = rules.evaluate(finding, cfg)
        record = {**finding, **verdict}
        context.append({k: record.get(k) for k in ("ts", "kind", "comm", "pid", "uid",
                                                   "target", "argv", "peer", "addr")})
        if verdict["severity"] == "INFO":
            out.append(record)
            continue
        if live and _is_backlog(finding, cfg, now):
            record["quiet"] = "backlog"
            out.append(record)
            if not dry_run:
                _event(verdict, finding)
            continue
        if (escalate_ok and budget > 0 and not dry_run
                and rules.ORDER.get(verdict["severity"], 0) >= threshold
                and not verdict["suppress"]):
            budget -= 1
            answer = _escalate(record, verdict["severity"], context, cfg)
            if answer:
                record["reasoning"] = answer
        out.append(record)
        if not dry_run:
            _event(verdict, finding)
            said = _door(verdict["line"], verdict["severity"], "garmr", key=alert_key(verdict, finding))
            if said:
                record["said"] = said
            else:  # the door is absent — never go silent
                _rune(verdict["line"], cfg)
                if rules.ORDER.get(verdict["severity"], 0) >= rules.ORDER["HIGH"]:
                    _speak(verdict["line"], cfg)
            if rules.ORDER.get(verdict["severity"], 0) >= rules.ORDER["HIGH"]:
                _speak(verdict["line"], cfg)
    return out


def main() -> int:
    parser = argparse.ArgumentParser(description="Garmr's judgement")
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--follow", action="store_true")
    parser.add_argument("--file")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--no-escalate", action="store_true", help="rules only, no model")
    parser.add_argument("--max-escalations", type=int, default=1,
                        help="how many findings may be reasoned about in one pass (default 1)")
    parser.add_argument("--max-lines", type=int, default=0,
                        help="lines judged in one pass (default hound.judge_batch, 2000; the rest waits)")
    args = parser.parse_args()

    cfg = common.load_config()
    if paused() and not args.file:
        print("garmr: the hound is PAUSED — nothing judged (bin/ward/garmr.sh resume)")
        return 0
    findings, offset_path, judged_path = _paths(cfg)
    source = args.file or findings
    try:
        os.stat(source)
    except PermissionError:
        # Not "no findings": the judge runs as the operator, and a root-only directory hides the
        # trace from it. Say the true thing, so a blind judge is never read as a quiet one.
        print(f"garmr: cannot read {source} — permission denied for uid {os.getuid()}; "
              f"the judge is blind until the operator may read the findings", file=sys.stderr)
        if not args.dry_run and not args.file:
            _door(f"the judge is blind: garmr cannot read {source}", "HIGH", key="garmr:judge-blind")
        return 1
    except FileNotFoundError:
        print(f"garmr: no findings yet at {source} — the hound has not written any")
        return 0

    inode = None
    if args.file:
        rows, _, end = _read_lines(source, 0, 0)
    else:
        batch = int((cfg.get("hound", {}) or {}).get("judge_batch", 2000) or 0)
        rows, inode, end = read_new(source, offset_path, limit=max(0, args.max_lines or batch))
    judged = judge(rows, cfg, args.dry_run,
                   max_escalations=max(0, args.max_escalations),
                   escalate_ok=not args.no_escalate, live=not args.file)

    if not args.dry_run:
        os.makedirs(os.path.dirname(judged_path), exist_ok=True)
        with open(judged_path, "a") as handle:
            for row in judged:
                handle.write(common.emit(row) + "\n")
        if not args.file:
            _save_offset(offset_path, end, inode)

    counts: dict[str, int] = {}
    for row in judged:
        counts[row["severity"]] = counts.get(row["severity"], 0) + 1
    if judged:
        print(common.emit({"judged": len(judged), "by_severity": counts,
                           "escalated": sum(1 for r in judged if r.get("reasoning")),
                           "quiet_backlog": sum(1 for r in judged if r.get("quiet"))}))
    for row in judged:
        if row["severity"] in ("HIGH", "CRITICAL"):
            print(row["line"])
        if row.get("reasoning", {}).get("text"):
            print(f"  ↳ {row['reasoning']['rung']}/{row['reasoning']['model']}: "
                  f"{row['reasoning']['text'][:300]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
