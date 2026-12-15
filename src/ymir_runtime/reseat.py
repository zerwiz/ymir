"""reseat — a seat that vanished is seated again, once, from its own branch.

Measured 2026-12-10: 99 of 105 recorded errand failures were "the pane held no agent". The arm
could say so, and nothing brought the worker back. Now the arm looks on every poll (`sweep`),
and a seat whose record still says `working:` while no agent stands in it is seated again:

  · same worktree (rebuilt from `eindri/<id>` when it is gone), same harness, same model and
    permission settings: the launch script the first seat ran;
  · the original brief, plus a short note that this is a resume and what the branch holds;
  · ONCE. The claim file `state/<id>.reseat` is taken before anything is touched; a second
    death is recorded `failed:` and left to the helm;
  · the helm is told either way, through its wake queue.

Never re-seated: an errand that ended, filed its report, was stopped or closed on purpose, or was
not seated by this engine. A backend that does not answer judges nobody dead.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Mapping

from . import backend as backend_mod
from . import heartbeat, lifecycle, paths, proc

CODE_ROOT = Path(__file__).resolve().parents[2]
HARNESS_PROCESSES = frozenset({"claude", "pi", "opencode", "codex", "hermes", "cursor-agent"})
# A claim this young means the re-seat is still running: the arm stays quiet about the empty pane.
IN_FLIGHT_SECONDS = 180


def claim_path(state: str | Path, seat_id: str) -> Path:
    return Path(state) / f"{seat_id}.reseat"


def claim(state: str | Path, seat_id: str, why: str) -> bool:
    """Take the errand's one re-seat. False when it was already taken."""
    try:
        fd = os.open(str(claim_path(state, seat_id)), os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    except OSError:
        return False
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        handle.write(f"{heartbeat.iso()} {why}\n")
    return True


def in_flight(state: str | Path, seat_id: str) -> bool:
    try:
        return time.time() - claim_path(state, seat_id).stat().st_mtime < IN_FLIGHT_SECONDS
    except OSError:
        return False


def ineligible(state: str | Path, seat_id: str, meta: Mapping[str, str]) -> str:
    """'' when this errand may be re-seated, else why not."""
    state = Path(state)
    if not meta.get("engine", "").startswith("ymir_runtime"):
        return "the seat was not made by this engine"
    terminal = lifecycle.terminal_event(state, seat_id)
    if terminal:
        if terminal in ("closed-by-hand", "vanished-by-hand"):
            return "its pane was closed by hand"
        return "it was closed"
    if meta.get("seat_state", "") in ("done", "failed", "needs-decision"):
        return "its seat is done"
    if claim_path(state, seat_id).exists():
        return "it was already re-seated once"
    if (state / f"{seat_id}.seat-closed").exists():
        return "the seat was closed on purpose"
    if (state / "eindri-reports" / f"{seat_id}.md").is_file():
        return "it filed its report"
    last = heartbeat.last_line(state, seat_id).strip()
    if not last.startswith("working:"):
        return f"its status is not working ({last[:60] or 'no status line'})"
    if meta.get("backend") not in backend_mod.BACKENDS or not meta.get("window"):
        return "the record names no pane"
    for key in ("launch", "prompt"):
        if not meta.get(key) or not Path(meta[key]).is_file():
            return f"its {key} file is gone"
    return ""


def process_in(worktree: str) -> bool:
    """Is a harness process standing in this worktree? A second agent must never join a first."""
    target = os.path.realpath(worktree)
    proc_root = Path("/proc")
    if not proc_root.is_dir():
        return False
    for entry in proc_root.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            if (entry / "comm").read_text(encoding="utf-8").strip() not in HARNESS_PROCESSES:
                continue
            if os.path.realpath(os.readlink(entry / "cwd")) == target:
                return True
        except OSError:
            continue
    return False


def agent_stands(
    meta: Mapping[str, str],
    *,
    env: Mapping[str, str] | None = None,
    runner: proc.Runner = proc.run,
    probe=proc.which,
) -> bool | None:
    """True/False when the backend answered; None when it did not (nobody is judged on silence)."""
    pane, worktree = meta.get("window", ""), meta.get("worktree", "")
    if meta.get("backend") == "tmux":
        listed = runner(["tmux", "list-panes", "-a", "-F", "#{window_id} #{pane_current_command}"])
        if not proc.ok(listed):
            return None
        commands = [line.split(" ", 1)[-1] for line in (listed.stdout or "").splitlines()
                    if line.split(" ", 1)[0] == pane]
        if any(c in HARNESS_PROCESSES or c == "node" for c in commands):
            return True
        return bool(worktree) and process_in(worktree)
    binary = backend_mod.herdr_bin(env=env, probe=probe) or "herdr"
    listed = runner([binary, "agent", "list"])
    if not proc.ok(listed):
        return None
    try:
        agents = json.loads(listed.stdout or "")["result"]["agents"]
    except (ValueError, KeyError, TypeError):
        return None
    real = os.path.realpath(worktree) if worktree else ""
    for agent in agents:
        if agent.get("pane_id") == pane:
            return True
        where = agent.get("foreground_cwd") or agent.get("cwd") or ""
        if real and where and os.path.realpath(where) == real:
            return True
    return bool(worktree) and process_in(worktree)


def pane_listed(
    meta: Mapping[str, str],
    *,
    env: Mapping[str, str] | None = None,
    runner: proc.Runner = proc.run,
    probe=proc.which,
) -> bool | None:
    """Is the recorded pane still listed by herdr? None when the backend cannot answer.

    A pane that is gone from herdr's pane list was CLOSED, not a crashed agent: closing
    a pane by hand must not be read as a vanish and re-seated (P-0155, plan 438)."""
    if meta.get("backend") != "herdr":
        return None
    pane = meta.get("window", "")
    if not pane:
        return None
    binary = backend_mod.herdr_bin(env=env, probe=probe) or "herdr"
    listed = runner([binary, "pane", "list"])
    if not proc.ok(listed):
        return None
    try:
        panes = json.loads(listed.stdout or "")["result"]["panes"]
    except (ValueError, KeyError, TypeError):
        return None
    if not isinstance(panes, list):
        return None
    return any(isinstance(row, dict) and row.get("pane_id") == pane for row in panes)


def tell_helm(state: str | Path, line: str, *, runner: proc.Runner = proc.run) -> bool:
    """One line into the helm's wake queue, through the one writer (bin/agents/eindri-wake-lib.sh).
    False when the line was not written."""
    lib = CODE_ROOT / "bin" / "agents" / "eindri-wake-lib.sh"
    return proc.ok(runner(["bash", "-c", '. "$1"; EINDRI_STATE="$2" eindri_queue_wake "$3"', "_", str(lib), str(state), line]))


def _branch_facts(worktree: str, base: str, runner: proc.Runner) -> str:
    def git(*args: str) -> str:
        done = runner(["git", "-C", worktree, *args])
        return (done.stdout or "").strip() if proc.ok(done) else ""

    branch = git("rev-parse", "--abbrev-ref", "HEAD") or "unknown"
    commits = git("log", "--oneline", f"{base}..HEAD") if base else ""
    dirty = git("status", "--short")
    return (
        f"- branch: `{branch}`\n"
        f"- commits already made:\n{_indent(commits) or '    none'}\n"
        f"- uncommitted files:\n{_indent(dirty) or '    none'}\n"
    )


def _indent(text: str, limit: int = 30) -> str:
    return "\n".join(f"    {line}" for line in text.splitlines()[:limit])


def reseat(
    seat_id: str,
    *,
    env: Mapping[str, str] | None = None,
    runner: proc.Runner = proc.run,
    probe=proc.which,
) -> tuple[bool, str]:
    """Seat a vanished errand again. Returns (seated, what happened)."""
    from .seat import _prove_seat  # the proof door is the seat's own; imported late to avoid a cycle

    environ = dict(env) if env is not None else dict(os.environ)
    roots = paths.resolve(environ)
    state = roots.state
    meta = heartbeat.read_meta(state, seat_id)
    if meta and in_flight(state, seat_id) and not meta.get("reseated"):
        # The arm started it a moment ago. It tells the helm itself; a caller that read this as a
        # refusal recorded the seat dead and woke the helm a second time.
        return True, "a re-seat is under way"
    why_not = ineligible(state, seat_id, meta) if meta else "no seat record"
    if why_not:
        return False, why_not
    stands = agent_stands(meta, env=environ, runner=runner, probe=probe)
    if stands is None:
        return False, "the backend did not answer"
    if stands:
        return False, "an agent stands in the seat"
    old = meta["window"]
    if pane_listed(meta, env=environ, runner=runner, probe=probe) is False:
        lifecycle.record(state, seat_id, "closed-by-hand",
                         f"the pane {old} was closed by hand", runner=runner, env=environ)
        return False, "its pane was closed by hand"
    if not claim(state, seat_id, f"the pane {old} held no agent"):
        return False, "it was already re-seated once"

    def fail(why: str) -> tuple[bool, str]:
        heartbeat.append(state, seat_id, f"failed: [liveness] the pane held no agent ({old}) and the one re-seat failed: {why}")
        tell_helm(state, f"seat {seat_id} is DEAD: pane {old} held no agent, and the re-seat failed ({why})", runner=runner)
        return False, why

    worktree = meta.get("worktree", "")
    branch = f"eindri/{seat_id}"
    if not Path(worktree).is_dir():
        added = runner(["git", "-C", meta.get("project", ""), "worktree", "add", "-f", worktree, branch])
        if not proc.ok(added):
            return fail(f"the worktree is gone and {branch} could not be checked out")

    prompt = Path(meta["prompt"])
    resume = prompt.with_name(f"{prompt.stem}.resume{prompt.suffix}")
    script_text = Path(meta["launch"]).read_text(encoding="utf-8")
    quoted = proc.shell_quote(str(prompt))
    if quoted not in script_text:
        return fail("its launch script does not name its prompt")
    resume.write_text(
        prompt.read_text(encoding="utf-8", errors="replace")
        + "\n\n---\n\n## You are resuming this errand\n\n"
        "The seat that held it vanished before it finished. You are in the same worktree. "
        "Read `git log` and `git status` first, do not redo finished work, and carry the errand to its end.\n\n"
        + _branch_facts(worktree, meta.get("worktree_base", ""), runner),
        encoding="utf-8",
    )
    script = state / f"{seat_id}.relaunch.sh"
    script.write_text(script_text.replace(quoted, proc.shell_quote(str(resume))), encoding="utf-8")
    script.chmod(0o755)

    # the empty pane, when it is still there, is closed so it does not hold the worktree
    stale = backend_mod.Seat(meta["backend"], old, meta.get("seat_workspace", ""))
    if backend_mod.alive(stale, env=environ, runner=runner, probe=probe):
        backend_mod.kill(stale, env=environ, runner=runner, probe=probe)

    seat_state_dir = Path(environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / "ymir" / "seats" / seat_id
    seat_state_dir.mkdir(parents=True, exist_ok=True)
    try:
        placed = backend_mod.launch(
            backend_mod.Backend(meta["backend"], "re-seat"),
            seat_id=seat_id,
            pane_cmd=f"bash {proc.shell_quote(str(script))}",
            cwd=worktree,
            seat_state_dir=seat_state_dir,
            env=environ,
            runner=runner,
            probe=probe,
        )
    except (RuntimeError, ValueError) as exc:
        return fail(str(exc))
    pane, seat_state, _note = _prove_seat(roots, placed, Path(worktree), runner=runner, env=environ)
    if not pane:
        return fail(f"no agent came up in {placed.target} ({seat_state})")

    meta.update({"window": pane, "seat_workspace": placed.workspace, "seat": "yes", "seat_state": seat_state,
                 "reseated": heartbeat.iso(), "reseated_from": old})
    if "seat_pane" in meta:
        meta["seat_pane"] = pane
    heartbeat.write_meta(state, seat_id, meta)
    heartbeat.append(state, seat_id, f"working: re-seated {heartbeat.iso()} in {pane} (the pane {old} held no agent)")
    tell_helm(state, f"seat {seat_id} vanished from {old} and was RE-SEATED once in {pane} from {branch} — "
                     f"read: herdr agent read {pane}", runner=runner)
    return True, pane


def start_detached(state: Path, seat_id: str, env: Mapping[str, str]) -> None:
    """The proof of a seat takes up to a minute; the arm's heartbeat must not wait for it."""
    child = dict(env)
    child["BROKK_STATE_OVERRIDE"] = str(state)
    child["PYTHONPATH"] = str(CODE_ROOT / "src")
    with (state / f"{seat_id}.reseat.log").open("a", encoding="utf-8") as log:
        subprocess.Popen(  # noqa: S603 - our own interpreter and module
            [sys.executable, "-m", "ymir_runtime", "reseat", seat_id],
            env=child, stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True,
        )


def sweep(
    state: Path,
    *,
    env: Mapping[str, str],
    runner: proc.Runner = proc.run,
    probe=proc.which,
    start=start_detached,
) -> list[str]:
    """The arm's look, once a heartbeat: start a re-seat for every vanished errand."""
    started: list[str] = []
    try:
        metas = sorted(state.glob("*.meta"))
    except OSError:
        return started
    for meta_file in metas:
        seat_id = meta_file.stem
        last = heartbeat.last_line(state, seat_id)
        if not last.startswith("working:"):
            continue  # the cheap test first: a closed record costs one read
        meta = heartbeat.read_meta(state, seat_id)
        if ineligible(state, seat_id, meta):
            continue
        if agent_stands(meta, env=env, runner=runner, probe=probe) is False:
            if pane_listed(meta, env=env, runner=runner, probe=probe) is False:
                lifecycle.record(state, seat_id, "closed-by-hand",
                                 f"the pane {meta.get('window', '')} was closed by hand",
                                 runner=runner, env=env)
                continue
            start(state, seat_id, env)
            started.append(seat_id)
    return started
