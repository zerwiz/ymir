#!/usr/bin/env python3
"""digest.py — the day's alarms of this machine in one short report, written without a model (plan 430).

  digest.sh [post]     write state/alarms/digest-<date>.md and send ONE wake naming it (housewatch, from 07:30)
  digest.sh print      print the report; write and send nothing
  digest.sh count [--since HOURS]   the alarm count: all lines, pages, digest, off

Reads: state/alarms/digest-*.jsonl (every line send.sh took) · state/ward/mem-ledger.jsonl (CPU and RAM per unit)
· state/governor.log (pauses, holds, resumes) · state/wake-ledger.log (pushes refused) · state/*.status (stalled
errands) · state/sessions/index.db (tokens per seat and harness) · decision.sh list · git log origin/main.
A source that is missing is said as missing, never guessed. Env: YMIR_HOME · DIGEST_NOW · DIGEST_SEND ·
DIGEST_DU_PATHS (paths whose size is measured for the growth line) · DIGEST_DECISIONS.
Exit: 0 · 1 the wake was not delivered · 2 usage.
"""
# card:
#   id: alarm-digest
#   does: fold a day of alarms, unit CPU and RAM, disk growth, governor acts, stalls, decisions and token spend into one report
#   when: what happened on this machine overnight; the morning alarm digest; count the alarms
#   run: bin/notify/digest.sh print
#   effect: read, write, network
#   test: bin/notify/tests/test_alarm_tiers.sh
#   reason: alarm-groups lists open loud alarms for the problem register; nothing folded the day's quiet ones into one report
# end card
from __future__ import annotations

import collections
import json
import os
import re
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tiers  # noqa: E402 — the one reader of the alarm table, beside this file

ROOT = Path(__file__).resolve().parents[2]
DU_PATHS = "~/.cache ~/work ~/CodeP ~/ymir ~/Documents ~/Downloads ~/.local/share /var/lib/docker /var/log"


def now() -> float:
    return float(os.environ.get("DIGEST_NOW") or time.time())


def home() -> Path:
    sys.path.insert(0, str(ROOT / "bin" / "ward" / "garmr"))
    try:
        import common

        return Path(common.ymir_home())
    except Exception:
        # the resolver is out of reach: the house's own bash resolver names the home, a guess never does
        out = subprocess.run(["bash", "-c", '. "$1/bin/vault/hoard-lib.sh" && ymir_home_root H && printf %s "$H"', "-", str(ROOT)],
                             capture_output=True, text=True, timeout=15).stdout.strip()
        return Path(os.path.expanduser(os.environ.get("YMIR_HOME") or out))


def text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace").replace("\0", "")
    except OSError:
        return ""


def json_lines(path: Path):
    for line in text(path).splitlines():
        try:
            yield json.loads(line)
        except ValueError:
            continue


def alarms(state: Path, since: float) -> list[dict]:
    rows = []
    for path in sorted((state / "alarms").glob("digest-*.jsonl")):
        rows += [r for r in json_lines(path) if r.get("ts", 0) >= since]
    return rows


def counts(rows: list[dict]) -> dict[str, int]:
    said = [r for r in rows if r.get("decision") == "send"]
    return {"alarms": len(rows), "pages": sum(r.get("tier") == "page" for r in said),
            "digest": sum(r.get("tier") == "digest" for r in said), "off": sum(r.get("tier") == "off" for r in said),
            "repeats": len(rows) - len(said)}


def shape(message: str) -> str:
    """One row per cause: numbers, pids and stamps folded, so a hot pid that repeats is one line."""
    return re.sub(r"\d+(\.\d+)?", "#", message)[:200]


def top_lines(rows: list[dict], limit: int = 15) -> list[str]:
    groups: dict[tuple, list[dict]] = collections.defaultdict(list)
    for r in rows:
        if r.get("tier") != "off" and r.get("source") != "digest":
            groups[(r.get("source"), shape(r.get("message", "")))].append(r)
    ranked = sorted(groups.values(), key=len, reverse=True)
    out = [f"- {len(g)}× {g[-1].get('source')}/{g[-1].get('severity')}"
           f"{' (paged)' if any(r.get('tier') == 'page' for r in g) else ''}: {g[-1].get('message', '')[:220]}"
           for g in ranked[:limit]]
    if len(ranked) > limit:
        out.append(f"- … {len(ranked) - limit} more kinds in state/alarms/")
    return out


def unit_hours(state: Path, since: float) -> list[str]:
    rows = []
    for r in json_lines(state / "ward" / "mem-ledger.jsonl"):
        try:
            t = time.mktime(time.strptime(r["t"], "%Y-%m-%dT%H:%M:%SZ")) - time.timezone
        except (KeyError, ValueError):
            continue
        if t >= since and r.get("kind") == "unit":
            rows.append((r.get("name"), t, r))
    if not rows:
        return ["- no memory-ledger sample in the window"]
    cpu, ram, last = collections.Counter(), collections.Counter(), {}
    for name, t, r in sorted(rows, key=lambda x: x[1]):
        prev = last.get(name)
        if prev and prev[1].get("gen") == r.get("gen"):
            cpu[name] += max(0.0, r.get("cpu_s", 0) - prev[1].get("cpu_s", 0)) / 3600
            ram[name] += (r.get("mem_mb", 0) + r.get("swap_mb", 0)) / 1024 * (t - prev[0]) / 3600
        last[name] = (t, r)
    names = sorted(set(cpu) | set(ram), key=lambda n: (cpu[n], ram[n]), reverse=True)[:8]
    return [f"- {n}: {cpu[n]:.2f} CPU-hours, {ram[n]:.1f} GB-hours" for n in names] or ["- one sample only"]


def disk_growth(state: Path, keep: bool) -> list[str]:
    """Each configured path's size now against the size at the last digest."""
    sizes = {}
    for raw in (os.environ.get("DIGEST_DU_PATHS") or DU_PATHS).split():
        path = os.path.expanduser(raw)
        if not os.path.isdir(path):
            continue
        try:
            done = subprocess.run(["du", "-sxk", path], capture_output=True, text=True, timeout=300)
            sizes[raw] = int(done.stdout.split()[0]) / 1024 / 1024
        except (subprocess.TimeoutExpired, IndexError, ValueError):
            continue
    kept = state / "alarms" / "du.json"
    try:
        before = json.loads(text(kept) or "{}")
    except ValueError:
        before = {}
    if keep and sizes:
        kept.parent.mkdir(parents=True, exist_ok=True)
        kept.write_text(json.dumps(sizes), encoding="utf-8")
    if not before:
        return ["- no earlier size to compare: this digest is the first measure"]
    grown = sorted(((v - before[k], k, v) for k, v in sizes.items() if k in before), reverse=True)
    return [f"- {k}: +{d:.1f} GB (now {v:.0f} GB)" for d, k, v in grown[:5] if d >= 0.5] or ["- no path grew 0.5 GB or more"]


def governor(state: Path, since: float) -> list[str]:
    acts = collections.Counter()
    last = {}
    stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(since))
    for line in text(state / "governor.log").splitlines():
        parts = line.split("\t")
        if len(parts) >= 5 and parts[0] >= stamp:
            acts[parts[2]] += 1
            last[parts[2]] = parts[4][:160]
    return [f"- {n}× {act}; last: {last[act]}" for act, n in acts.most_common()] or ["- none"]


def stalled(state: Path) -> list[str]:
    out = []
    for path in state.glob("*.status"):
        lines = text(path).strip().splitlines()
        age = (now() - path.stat().st_mtime) / 3600
        if lines and re.search(r"\b(working|blocked|waiting|stalled)\b", lines[-1], re.I) and 1 <= age <= 48:
            out.append((age, f"- {path.stem}: quiet {age:.0f} h — {lines[-1][:120]}"))
    return [line for _, line in sorted(out, reverse=True)[:8]] or ["- none"]


def command(argv: list[str]) -> list[str]:
    try:
        done = subprocess.run(argv, capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        return []
    return [x for x in done.stdout.splitlines() if x.strip()] if done.returncode == 0 else []


def merges_and_refusals(state: Path, since: float) -> list[str]:
    repo = os.environ.get("DIGEST_REPO") or os.path.expanduser("~/ymir")
    log = command(["git", "-C", repo, "log", "origin/main", f"--since=@{int(since)}", "--first-parent", "--format=%s"])
    out = [f"- merged to main: {len(log)}"] + [f"  - {s[:120]}" for s in log[:10]]
    stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(since))
    refused = [x for x in text(state / "wake-ledger.log").splitlines()
               if "PUSH REFUSED" in x and x.split("\t")[0].split()[-1] >= stamp[:10]]
    return out + [f"- pushes refused: {len(refused)}"]


def decisions() -> list[str]:
    argv = os.environ.get("DIGEST_DECISIONS", "").split() or ["bash", str(ROOT / "bin/agents/decision.sh"), "list"]
    rows = [x.strip() for x in command(argv) if re.match(r"\s*D-\d+", x)]
    return [f"- open: {len(rows)}"] + [f"  - {r[:160]}" for r in rows[:6]]


def token_spend(state: Path, since: float) -> list[str]:
    index = state / "sessions" / "index.db"
    if not index.is_file():
        return ["- no session index on this machine (bin/records/sessions.sh scan)"]
    try:
        con = sqlite3.connect(f"file:{index}?mode=ro", uri=True)
        rows = con.execute(
            "SELECT s.tool, s.cwd, SUM(p.tin), SUM(p.tout) FROM spans p JOIN sessions s ON s.id=p.session "
            "WHERE p.ts>=? GROUP BY s.tool, s.cwd", (since,)).fetchall()
        con.close()
    except sqlite3.Error as err:
        return [f"- the session index could not be read: {err}"]
    seats: dict[tuple, list[int]] = collections.defaultdict(lambda: [0, 0])
    for tool, cwd, tin, tout in rows:
        seat = seats[(tool, Path(cwd).name if cwd else "unnamed")]
        seat[0] += tin or 0
        seat[1] += tout or 0
    ranked = sorted(seats.items(), key=lambda kv: sum(kv[1]), reverse=True)
    total = [sum(v[i] for v in seats.values()) for i in (0, 1)]
    return [f"- all seats: {total[0]:,} in, {total[1]:,} out"] + [
        f"  - {tool} · {seat}: {v[0]:,} in, {v[1]:,} out" for (tool, seat), v in ranked[:8]]


def report(post: bool) -> tuple[str, dict]:
    base = home()
    state = Path(os.environ.get("YMIR_STATE_DIR") or base / "state")
    since = now() - 24 * 3600
    rows = alarms(state, since)
    n = counts(rows)
    if post and (state / "sessions" / "index.db").is_file():
        command(["bash", str(ROOT / "bin/records/sessions.sh"), "scan", "--since", "2"])
    host = os.uname().nodename.split(".")[0].lower()
    parts = [f"# Alarm digest — {host} — {time.strftime('%Y-%m-%d %H:%M', time.localtime(now()))}",
             f"Last 24 hours: {n['alarms']} alarm lines: {n['pages']} paged, {n['digest']} waiting here, "
             f"{n['off']} off, {n['repeats']} repeats not said again.",
             f"Alarm table: {tiers.table_path(str(base))}"]
    for title, body in (("Alarms, by kind", top_lines(rows) or ["- none"]),
                        ("CPU and RAM by unit", unit_hours(state, since)),
                        ("Disk growth", disk_growth(state, post)),
                        ("Governor", governor(state, since)),
                        ("Quiet errands", stalled(state)),
                        ("Merges and pushes", merges_and_refusals(state, since)),
                        ("Decisions waiting for the operator", decisions()),
                        ("Token spend by harness and seat", token_spend(state, since))):
        parts += ["", f"## {title}", *body]
    return "\n".join(parts) + "\n", n


def main(argv: list[str]) -> int:
    mode = argv[0] if argv else "post"
    if mode in ("-h", "--help"):
        print(__doc__.split("\n")[0])
        return 0
    state = Path(os.environ.get("YMIR_STATE_DIR") or home() / "state")
    if mode == "count":
        hours = float(argv[argv.index("--since") + 1]) if "--since" in argv else 24.0
        n = counts(alarms(state, now() - hours * 3600))
        print("alarms{alarms,pages,digest,off,repeats}:\n  " + ",".join(str(n[k]) for k in n))
        return 0
    if mode not in ("post", "print"):
        print("usage: digest.sh [post | print | count [--since HOURS]]", file=sys.stderr)
        return 2
    body, n = report(post=mode == "post")
    if mode == "print":
        print(body, end="")
        return 0
    date = time.strftime("%Y-%m-%d", time.localtime(now()))
    out = state / "alarms" / f"digest-{date}.md"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(body, encoding="utf-8")
    host = os.uname().nodename.split(".")[0].lower()
    door = os.environ.get("DIGEST_SEND") or str(ROOT / "bin/notify/send.sh")
    done = subprocess.run(
        ["bash", door, "--source", "digest", "--severity", "MEDIUM", "--key", f"report:digest:{host}:{date}",
         "--message", f"alarm digest {host}: {n['alarms']} lines, {n['pages']} paged, "
                      f"{n['digest']} waiting — read {out}"], timeout=120, check=False)
    print(f"digest: {out}")
    return 0 if done.returncode == 0 else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
