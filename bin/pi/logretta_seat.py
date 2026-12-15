#!/usr/bin/env python3
"""logretta_seat.py — one council seat: a read-only `pi` or `claude` child, run where the operator can watch it.

    logretta_seat.py ask --seat S --model M --sitting DIR [--pane ID] [--persona FILE] [--harness pi|claude]
                         [--timeout SECONDS] [--max-chars N] [--allowance seats|chair|NAME]
                         [--cwd DIR]                                          < prompt
    logretta_seat.py run JOBDIR                  (what `ask` types into the seat's pane)

The seat may read the tree and nothing else (`--tools read,grep,find,ls`, the shape
`.pi/extensions/logretta/runner.ts` gives its seats), and the prompt goes over stdin, never argv. `--harness claude`
runs the Claude Code CLI with Read, Grep and Glob and nothing inherited (bin/pi/logretta_claude.py).
With --pane the child runs in that herdr pane, printing what it reads and says; without one it runs
here and prints the same to stderr. Stdout of `ask` is the answer alone.

Two budgets, both the stack's: --timeout is wall clock per seat; --max-chars is the characters one
ALLOWANCE may bring back, counted in DIR/spent-<allowance>.

The seats share one allowance; the CHAIR has its own (2026-12-11). A council whose chair is refused by what
the seats spent has no division and no verdict — and a council with no verdict is no council. The extension's
arbiter round spends the same way: it calls `runRound` afresh, so the arbiter's counter starts at zero rather
than inheriting the seats' total (`.pi/extensions/logretta/index.ts`).

Exit: 0 answered · 1 the seat failed or timed out · 2 usage · 6 the sitting's budget is spent.
"""
from __future__ import annotations

import argparse
import fcntl
import json
import os
import shlex
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from logretta_claude import claude_argv, claude_env  # noqa: E402

READ_TOOLS = "read,grep,find,ls"
PANE_GRACE = 60  # seconds past the seat's own timeout before the caller gives the pane up


def require_model(model: str, harness: str) -> bool:
    """Refuse a model this seat's catalogue does not serve, naming the nearest listed one (plan 437)."""
    door = Path(__file__).resolve().parents[2] / "bin" / "model" / "catalog.sh"
    if not door.is_file():
        return True
    try:
        r = subprocess.run(["bash", str(door), "--require", model, "--harness", harness or "pi"],
                           capture_output=True, text=True)
    except OSError:
        return True
    if r.returncode != 0:
        msg = (r.stderr or r.stdout or "the model catalogue refused it").strip()
        print(msg, file=sys.stderr)
        return False
    return True


def seat_argv(pi: str, model: str, persona: str) -> list[str]:
    argv = [pi, "-p", "--mode", "json", "--no-session", "--no-extensions", "--model", model, "--tools", READ_TOOLS]
    return argv + (["--append-system-prompt", persona] if persona else [])


def child_argv(spec: dict) -> list[str]:
    if spec.get("harness") != "claude":
        return seat_argv(spec["pi"], spec["model"], spec["persona"])
    return claude_argv(spec["claude"], spec["model"], spec["persona"]) + [
        "-p", "--output-format", "stream-json", "--verbose", "--no-session-persistence"]


def write_result(job: Path, ok: bool, text: str, error: str = "") -> None:
    part = job / "result.part"
    part.write_text(json.dumps({"ok": ok, "text": text, "error": error}), encoding="utf-8")
    part.replace(job / "result.json")


def run(job: Path, show=None) -> int:
    """Run the child, show its work as it happens, and leave result.json behind."""
    show = show or sys.stdout
    spec = json.loads((job / "job.json").read_text(encoding="utf-8"))

    def say(text: str) -> None:
        show.write(text)
        show.flush()

    say(f"\n── {spec['seat']} · {spec['model']} · reads {spec['cwd']} · {spec['timeout']}s ──\n")
    errors = tempfile.TemporaryFile("w+")
    harness = spec.get("harness") or "pi"
    try:
        child = subprocess.Popen(
            child_argv(spec), cwd=spec["cwd"], text=True, env=claude_env() if harness == "claude" else None,
            errors="replace", stdin=(job / "prompt.md").open(encoding="utf-8"),
            stdout=subprocess.PIPE, stderr=errors, start_new_session=True,
        )
    except (OSError, ValueError) as error:
        write_result(job, False, "", f"{harness} could not start: {error}")
        say(f"{harness} could not start: {error}\n")
        return 1
    expired = threading.Event()

    def expire() -> None:
        expired.set()
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass

    timer = threading.Timer(spec["timeout"], expire)
    timer.start()
    # The answer is the LAST message's text: what a seat says between two reads is its working, not its report.
    answer, current, failed = "", "", ""
    try:
        for line in child.stdout:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            kind = event.get("type")
            if kind == "message_update":
                update = event.get("assistantMessageEvent") or {}
                if update.get("type") == "text_delta":
                    current += update.get("delta", "")
                    say(update.get("delta", ""))
            elif kind == "message_end":
                answer, current = current.strip() or answer, ""
            elif kind == "tool_execution_start":
                say(f"\n  → {event.get('toolName')} {json.dumps(event.get('args'))[:160]}\n")
            elif kind == "assistant":  # claude: one event per message
                for part in (event.get("message") or {}).get("content") or []:
                    if part.get("type") == "text":
                        say(part.get("text", ""))
                    elif part.get("type") == "tool_use":
                        say(f"\n  → {part.get('name')} {json.dumps(part.get('input'))[:160]}\n")
            elif kind == "result":  # claude's last word, or why there is none
                if event.get("is_error"):
                    failed = str(event.get("result") or event.get("subtype"))[-400:]
                else:
                    answer = str(event.get("result") or "").strip()
        child.wait()
    finally:
        timer.cancel()
    answer = current.strip() or answer
    if expired.is_set():
        error = f"timed out after {spec['timeout']}s"
    elif failed:
        error = failed
    elif child.returncode != 0:
        errors.seek(0)
        error = errors.read().strip()[-400:] or f"{harness} exited {child.returncode}"
    else:
        error = "" if answer else "the seat said nothing"
    write_result(job, not error, answer, error)
    say(f"\n── {spec['seat']} {'done' if not error else 'FAILED: ' + error} ──\n")
    return 1 if error else 0


def ledger_for(sitting: Path, allowance: str) -> Path:
    """The ledger one allowance draws on: `spent-seats` for every seat, `spent-<name>` for another.

    Kept apart on purpose. The chair's division and verdict are the council's whole crossing; they must not
    be refused because the seats spent the budget first.
    """
    return sitting / f"spent-{allowance}"


def spend(sitting: Path, text: str, limit: int, allowance: str = "seats") -> str:
    """Count the answer against the allowance's budget, cutting it at the line and saying so."""
    with ledger_for(sitting, allowance).open("a+", encoding="utf-8") as ledger:
        fcntl.flock(ledger, fcntl.LOCK_EX)
        ledger.seek(0)
        spent = int(ledger.read() or 0)
        left = max(limit - spent, 0)
        kept = text if len(text) <= left else text[:left] + f"\n(BUDGET: cut at max_total_chars={limit} for the {allowance} allowance)"
        ledger.seek(0)
        ledger.truncate()
        ledger.write(str(spent + min(len(text), left)))
    return kept


def spent_already(sitting: Path, allowance: str = "seats") -> int:
    try:
        return int(ledger_for(sitting, allowance).read_text() or 0)
    except (OSError, ValueError):
        return 0


def ask(args: argparse.Namespace, prompt: str) -> int:
    if not require_model(args.model, args.harness):
        print(f"seat {args.seat}: model {args.model} is refused — no seat was run", file=sys.stderr)
        return 3
    sitting = Path(args.sitting).resolve()
    sitting.mkdir(parents=True, exist_ok=True)
    if spent_already(sitting, args.allowance) >= args.max_chars:
        print(f"seat {args.seat}: BUDGET — the {args.allowance} allowance has spent "
              f"max_total_chars={args.max_chars}", file=sys.stderr)
        return 6
    job = Path(tempfile.mkdtemp(prefix=f"{args.seat}-", dir=sitting))
    (job / "prompt.md").write_text(prompt, encoding="utf-8")
    (job / "job.json").write_text(json.dumps({
        "seat": args.seat, "model": args.model, "persona": args.persona, "timeout": args.timeout,
        "cwd": args.cwd, "pi": os.environ.get("LOGRETTA_PI", "pi"),
        "harness": args.harness, "claude": os.environ.get("LOGRETTA_CLAUDE", "claude"),
    }), encoding="utf-8")
    in_pane = False
    if args.pane:
        command = shlex.join(["python3", str(Path(__file__).resolve()), "run", str(job)])
        try:
            in_pane = subprocess.run(["herdr", "pane", "run", args.pane, command],
                                     capture_output=True, timeout=30).returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            pass
        if not in_pane:
            print(f"seat {args.seat}: pane {args.pane} refused the run — running here", file=sys.stderr)
    result_file = job / "result.json"
    if in_pane:
        deadline = time.monotonic() + args.timeout + PANE_GRACE
        while not result_file.exists() and time.monotonic() < deadline:
            time.sleep(0.5)
    else:
        run(job, show=sys.stderr)
    if not result_file.exists():
        print(f"seat {args.seat}: no result from pane {args.pane} — {job}", file=sys.stderr)
        return 1
    result = json.loads(result_file.read_text(encoding="utf-8"))
    if not result["ok"]:
        print(f"seat {args.seat}: {result['error']}", file=sys.stderr)
        return 1
    print(spend(sitting, result["text"], args.max_chars, args.allowance))
    return 0


def main(argv: list[str] | None = None) -> int:
    top = argparse.ArgumentParser(prog="logretta_seat.py", description=__doc__.split("\n")[0])
    verbs = top.add_subparsers(dest="verb", required=True)
    one = verbs.add_parser("ask")
    one.add_argument("--seat", required=True)
    one.add_argument("--model", required=True)
    one.add_argument("--sitting", required=True)
    one.add_argument("--pane", default="")
    one.add_argument("--persona", default="")
    one.add_argument("--harness", choices=("pi", "claude"), default="pi")
    one.add_argument("--timeout", type=int, default=180)
    one.add_argument("--max-chars", type=int, default=60000)
    one.add_argument("--allowance", default="seats",
                     help="whose budget this call draws on: the seats share 'seats'; the chair has its own")
    one.add_argument("--cwd", default=os.getcwd())
    verbs.add_parser("run").add_argument("job")
    args = top.parse_args(argv)
    if args.verb == "run":
        return run(Path(args.job))
    return ask(args, sys.stdin.read())


if __name__ == "__main__":
    sys.exit(main())
