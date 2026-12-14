"""breaker — the circuit breaker every loop shares (plan 304 phase 4), enforced below the agent.

  key claim|done|release <key>     one side effect, once. claim: 0 yours · 10 already done (no-op) · 11 in flight
  attempt <loop> <goal>            count one try at a goal; past the cap (3) it ends `escalated`, one wake (exit 12)
  spend <loop> <session> <usd>     record a session's running cost; budget <loop> exits 13 over the daily cap
  errand <id> --worktree <dir>     read the errand's session: same call 3 times in a row is stuck (14); over budget (13)
  end <loop> <goal> <reason>       a loop's terminal reason: success · no-op · blocked · budget · escalated
  reset <goal>                     the operator's word: forget a goal's attempts
  report [--days N]                terminal reasons by loop

State: <state>/breaker (YMIR_BREAKER_DIR overrides). events.jsonl is append-only; state.json is what it folds to.
"""

from __future__ import annotations

import argparse
import contextlib
import fcntl
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Mapping, Sequence

from . import paths
from .sessions import collect, common, reader

CODE_ROOT = Path(__file__).resolve().parents[2]
REASONS = ("success", "no-op", "blocked", "budget", "escalated")
ATTEMPT_CAP = 3
REPEAT_CAP = 3
CLAIM_TTL = 900
# The loops a clock starts carry a default daily cap; a hand-sent errand is capped only when the home names a figure.
DEFAULT_CAPS = {"rework": 25.0, "judge": 25.0}

OK, ALREADY, BUSY, ESCALATED, OVER_BUDGET, STUCK = 0, 10, 11, 12, 13, 14


def directory(env: Mapping[str, str]) -> Path:
    if env.get("YMIR_BREAKER_DIR"):
        return Path(env["YMIR_BREAKER_DIR"])
    clean = dict(env)
    # a worker's private harness state is never where the house's keys live (eindri_helm_state's rule)
    if clean.get("BROKK_STATE_OVERRIDE") and clean.get("BROKK_STATE_OVERRIDE") == clean.get("BROKK_MACHINE_STATE_DIR"):
        del clean["BROKK_STATE_OVERRIDE"]
    return paths.resolve(clean).state / "breaker"


class Breaker:
    def __init__(self, env: Mapping[str, str] | None = None, now: float | None = None):
        self.env = common.environment(env)
        self.dir = directory(self.env)
        self._now = now

    def now(self) -> float:
        return self._now if self._now is not None else time.time()

    def today(self) -> str:
        return time.strftime("%Y-%m-%d", time.gmtime(self.now()))

    @contextlib.contextmanager
    def state(self):
        """The folded state, under one lock: read, change, write. An unreadable file is an error, never empty."""
        self.dir.mkdir(parents=True, exist_ok=True)
        with (self.dir / ".lock").open("a") as lock:
            fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
            path = self.dir / "state.json"
            data = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
            for name in ("keys", "attempts", "spend"):
                data.setdefault(name, {})
            yield data
            fresh = path.with_suffix(".tmp")
            fresh.write_text(json.dumps(data, sort_keys=True), encoding="utf-8")
            os.replace(fresh, path)

    def event(self, kind: str, **fields) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        row = {"at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(self.now())), "kind": kind, **fields}
        with (self.dir / "events.jsonl").open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")

    # ── idempotency keys ────────────────────────────────────────────────────
    def claim(self, key: str, ttl: int = CLAIM_TTL) -> tuple[int, str]:
        with self.state() as data:
            row = data["keys"].get(key)
            if row and row["done"]:
                return ALREADY, f"no-op: {key} was already done at {row['done']} {row.get('result', '')}".rstrip()
            if row and self.now() - row["claimed"] < ttl:
                return BUSY, f"busy: {key} is being done by another run — not doing it twice"
            data["keys"][key] = {"claimed": self.now(), "done": ""}
        return OK, f"claimed: {key}"

    def done(self, key: str, result: str = "") -> None:
        stamp = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(self.now()))
        with self.state() as data:
            data["keys"][key] = {"claimed": self.now(), "done": stamp, "result": result}
        self.event("done", key=key, result=result)

    def release(self, key: str) -> None:
        """The act failed: give the key back. A done key is never released."""
        with self.state() as data:
            if not data["keys"].get(key, {}).get("done"):
                data["keys"].pop(key, None)

    # ── one wake per key ────────────────────────────────────────────────────
    def wake(self, key: str, line: str) -> bool:
        if self.claim(f"wake:{key}")[0] != OK:
            return False
        queue = self.dir.parent / ".wake-queue"
        flat = " ".join(line.split())
        with queue.open("a", encoding="utf-8") as fh:
            fh.write(f"{time.strftime('%Y-%m-%d %H:%M %Z', time.localtime(self.now()))} — {flat}\tclass=report\n")
        self.done(f"wake:{key}")
        return True

    # ── terminal reasons ────────────────────────────────────────────────────
    def end(self, loop: str, goal: str, reason: str, detail: str = "", wake: bool = False) -> None:
        if reason not in REASONS:
            raise ValueError(f"a loop ends {' · '.join(REASONS)}, not '{reason}'")
        self.event("end", loop=loop, goal=goal, reason=reason, detail=detail)
        if wake:
            self.wake(f"{loop}:{goal}:{reason}", f"{loop} loop ended {reason} on {goal}: {detail}")

    # ── the run cap ─────────────────────────────────────────────────────────
    def attempt(self, loop: str, goal: str, cap: int = ATTEMPT_CAP) -> tuple[int, str]:
        key = f"{loop}:{goal}"
        with self.state() as data:
            row = data["attempts"].setdefault(key, {"n": 0, "escalated": False})
            if row["n"] < cap:
                row["n"] += 1
                return OK, f"attempt {row['n']}/{cap}: {key}"
            first, row["escalated"] = not row["escalated"], True
        if first:
            self.end(loop, goal, "escalated", f"{cap} attempts spent; a person decides now", wake=True)
        return ESCALATED, f"escalated: {key} spent its {cap} attempts — not tried again"

    def reset(self, goal: str) -> int:
        with self.state() as data:
            gone = [k for k in data["attempts"] if k == goal or k.split(":", 1)[1] == goal]
            for k in gone:
                del data["attempts"][k]
                data["keys"].pop(f"wake:{k}:escalated", None)
        self.event("reset", goal=goal, cleared=len(gone))
        return len(gone)

    # ── the daily cost cap ──────────────────────────────────────────────────
    def cap_of(self, loop: str) -> float | None:
        for name in (f"YMIR_LOOP_COST_CAP_{loop.upper().replace('-', '_')}_USD", "YMIR_LOOP_COST_CAP_USD"):
            if self.env.get(name):
                return float(self.env[name])
        return DEFAULT_CAPS.get(loop)

    def spend(self, loop: str, session: str, total: float) -> None:
        """`total` is the session's cost so far; only the growth since the last reading is added to today."""
        with self.state() as data:
            row = data["spend"].setdefault(session, {"total": 0.0, "days": {}})
            grown = total - row["total"]
            if grown <= 0:
                return
            row["total"] = total
            slot = f"{self.today()}/{loop}"
            row["days"][slot] = row["days"].get(slot, 0.0) + grown
        self.event("spend", loop=loop, session=session, usd=round(grown, 6))

    def spent(self, loop: str) -> float:
        slot = f"{self.today()}/{loop}"
        with self.state() as data:
            return sum(row["days"].get(slot, 0.0) for row in data["spend"].values())

    def budget(self, loop: str) -> tuple[int, str]:
        cap, used = self.cap_of(loop), self.spent(loop)
        if cap is None or used < cap:
            return OK, f"budget: {loop} spent ${used:.2f} today of {'no cap' if cap is None else f'${cap:.2f}'}"
        line = f"spent ${used:.2f} today, cap ${cap:.2f}"
        self.end(loop, self.today(), "budget", line, wake=True)
        return OVER_BUDGET, f"budget: {loop} {line}"

    def report(self, days: int = 1) -> dict:
        since = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(self.now() - days * 86400))
        path, counts = self.dir / "events.jsonl", {}
        for line in path.read_text(encoding="utf-8").splitlines() if path.exists() else []:
            row = json.loads(line)
            if row["kind"] == "end" and row["at"] >= since:
                counts[(row["loop"], row["reason"])] = counts.get((row["loop"], row["reason"]), 0) + 1
        return counts


# ── the no-progress detector and the cost of a session: the scanner's reader, no second one ──

def stuck_call(events: list[dict], cap: int = REPEAT_CAP) -> str:
    """The tool's name when the session's LAST `cap` calls are one tool with the same arguments, else ''."""
    calls = [c for e in events if e["type"] == "assistant_message" for c in e.get("toolCalls") or []]
    tail = calls[-cap:]
    if len(tail) < cap or len({(c.get("name"), c.get("sig")) for c in tail}) != 1 or not tail[0].get("sig"):
        return ""
    return tail[0].get("name") or "unknown"


def price(model: str, env: Mapping[str, str]) -> dict | None:
    """Dollars per million tokens, from the catalogue door."""
    done = subprocess.run(["bash", str(CODE_ROOT / "bin/model/catalog.sh"), "--price", model], env=dict(env),
                          capture_output=True, text=True, timeout=30, check=False)
    if done.returncode != 0:
        return None
    cells = [c.strip().strip('"') for c in done.stdout.strip().splitlines()[-1].split(",")]
    return dict(zip(("input", "output", "cacheRead", "cacheWrite"), (float(c) for c in cells[1:5])))


def session_cost(events: list[dict], env: Mapping[str, str]) -> tuple[float, int]:
    """(dollars, unpriced responses). The harness's own figure wins; else tokens at the catalogue's price."""
    total, unpriced, prices, model = 0.0, 0, {}, ""
    for event in events:
        model = event.get("model") or model
        usage = event.get("usage")
        if not usage:
            continue
        if usage.get("costUsd") is not None:
            total += usage["costUsd"]
            continue
        if model not in prices:
            prices[model] = price(model, env) if model else None
        if prices[model] is None:
            unpriced += 1
            continue
        total += sum((usage.get(k) or 0) * v for k, v in prices[model].items()) / 1e6
    return total, unpriced


def session_files(harness: str, worktree: str, since: float, env: Mapping[str, str]) -> list[Path]:
    """This worktree's sessions, newest last."""
    needle = f'"cwd":{json.dumps(worktree)}'
    found = []
    for name, root in collect.roots(env).items():
        if (harness and harness != name) or not root.is_dir():
            continue
        for path in root.rglob("*.jsonl"):
            try:
                stamp = path.stat().st_mtime
                if stamp < since:
                    continue
                with path.open("rb") as fh:
                    head = fh.read(262144).decode("utf-8", "replace")
            except OSError:
                continue
            if needle in head or needle.replace('":"', '": "') in head:
                found.append((stamp, path))
    return [path for _, path in sorted(found)]


def loop_of(errand: str) -> str:
    if errand.startswith("rework-"):
        return "rework"
    if errand.startswith("pr-") and errand.endswith("-review"):
        return "judge"
    return "errand"


def errand(brk: Breaker, task: str, worktree: str, harness: str = "", since: float = 0) -> tuple[int, str]:
    files = session_files(harness if harness in ("pi", "claude", "codex") else "", worktree, since, brk.env)
    if not files:
        return OK, f"no session to read for {task}"
    loop, repeated = loop_of(task), ""
    for path, events, error in reader.read(files, brk.env):
        if error:
            return OK, f"the session of {task} cannot be read: {error}"
        cost, _ = session_cost(events, brk.env)
        brk.spend(loop, str(path), cost)
        if path == files[-1]:
            repeated = stuck_call(events)
    if repeated:
        why = f"no progress: {repeated} was called {REPEAT_CAP} times in a row with the same arguments"
        brk.end(loop, task, "blocked", why, wake=True)
        return STUCK, why
    return brk.budget(loop)


def main(argv: Sequence[str] | None = None, env: Mapping[str, str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="breaker.sh", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="verb", required=True)
    key = sub.add_parser("key")
    key.add_argument("action", choices=["claim", "done", "release"])
    key.add_argument("key")
    key.add_argument("--result", default="")
    key.add_argument("--ttl", type=int, default=CLAIM_TTL)
    for name in ("attempt", "end"):
        p = sub.add_parser(name)
        p.add_argument("loop")
        p.add_argument("goal")
    sub.choices["attempt"].add_argument("--cap", type=int, default=ATTEMPT_CAP)
    sub.choices["end"].add_argument("reason", choices=REASONS)
    sub.choices["end"].add_argument("--detail", default="")
    sub.choices["end"].add_argument("--wake", action="store_true")
    p = sub.add_parser("spend")
    p.add_argument("loop")
    p.add_argument("session")
    p.add_argument("usd", type=float)
    sub.add_parser("budget").add_argument("loop")
    p = sub.add_parser("errand")
    p.add_argument("id")
    p.add_argument("--worktree", required=True)
    p.add_argument("--harness", default="")
    p.add_argument("--since", type=float, default=0)
    sub.add_parser("reset").add_argument("goal")
    sub.add_parser("report").add_argument("--days", type=int, default=1)
    args = parser.parse_args(argv)
    brk = Breaker(env)
    code, text = OK, ""
    if args.verb == "key":
        if args.action == "claim":
            code, text = brk.claim(args.key, args.ttl)
        elif args.action == "done":
            brk.done(args.key, args.result)
        else:
            brk.release(args.key)
    elif args.verb == "attempt":
        code, text = brk.attempt(args.loop, args.goal, args.cap)
    elif args.verb == "end":
        args.loop = loop_of(args.goal) if args.loop == "errand" else args.loop
        brk.end(args.loop, args.goal, args.reason, args.detail, args.wake)
    elif args.verb == "spend":
        brk.spend(args.loop, args.session, args.usd)
    elif args.verb == "budget":
        code, text = brk.budget(args.loop)
    elif args.verb == "errand":
        try:
            code, text = errand(brk, args.id, args.worktree, args.harness, args.since)
        except common.ScanError as exc:
            code, text = 1, str(exc)
    elif args.verb == "reset":
        text = f"reset: {brk.reset(args.goal)} goal(s) cleared"
    else:
        counts = brk.report(args.days)
        print(f"loops[{len(counts)}]{{loop,reason,count}}:")
        for (loop, reason), n in sorted(counts.items()):
            print(f'  "{loop}","{reason}","{n}"')
    if text:
        print(text)
    return code


if __name__ == "__main__":
    sys.exit(main())
