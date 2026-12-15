"""The factory road — an errand seated AS a Smiðja run, not as a free-form pane.

herdr panes are versatile; Smiðja is controlled (plan 315). A pane takes
open-ended work: exploration, repair on a live seat, research, anything whose
steps are not known up front. A Smiðja run takes a code change with a testable
acceptance: plan → build → test → review → document, a gate on every agent
phase, and a trace in `smidja.db`.

Both roads share the worktree, the seat record, the status log and the report
road (`bin/agents/eindri-acclaim.sh`). What differs is who says "done": on this
road the trace does. `verdict()` reads the run's own phase rows and gate
results; the exit of the process in the pane decides nothing.

    python3 -m ymir_runtime factory choose  --project <dir> --id <id> --brief-text <text>
    python3 -m ymir_runtime factory run     <seat-id> --state <dir>
    python3 -m ymir_runtime factory verdict <smidja-id> [--db <path>] [--chain sdlc] [--json]
"""

from __future__ import annotations

import argparse
import json
import os
import re
import secrets
import shlex
import sqlite3
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Mapping, Sequence

from . import harness, heartbeat, paths, proc, worktree as worktree_mod


@dataclass(frozen=True)
class Chain:
    script: str
    #: the phase families that must be on record, each green, before the run is done
    required: tuple[str, ...]


CHAINS = {
    "sdlc": Chain("smidja_simple_sdlc.py", ("plan", "build", "test", "review", "document")),
}
CONFIG = "smidja/smidja_smidja_config/smidja.config.yaml"
#: The ONE table of provider → the variable pi reads for its key: the operator's own file,
#: `$YMIR_HOME/config/vault-keys.yaml` (one `<provider>: <VARIABLE>` per line). It is the only source —
#: no default provider lives in this code, because a provider named here is a claim about someone
#: else's machine (RULES/07-A). `config/vault-keys.yaml.example` documents the shape; the live file is
#: the operator's and stays in the home.
VAULT_KEYS_FILE = ("config", "vault-keys.yaml")

_APPENDED = re.compile(r"\n(?:---\s*\n\s*)?<!-- (?:well-recall|eindri-sender):")
_TASK = re.compile(r"(?ms)^# Task\b[^\n]*\n(.*?)(?=^# |\Z)")
_DONE = re.compile(r"(?im)^[ \t]*(?:[-*][ \t]*)?\**done (?:when|means)\**[ \t]*:\**[ \t]*(\S.*)$")
_TEST_LINE = re.compile(r"(?im)^[ \t]*(?:[-*][ \t]*)?test command[ \t]*:[ \t]*`?([^`\n]+?)`?[ \t]*$")
_WANTS_PR = re.compile(r"(?i)\b(?:push[- ]and[- ]PR|open(?:s)? (?:a |one )?(?:PR|pull request)|gh pr create|direct-PR)\b")
_NO_PR = re.compile(r"(?i)\b(?:local[- ]only|do not push|never push|no PR)\b")


# ── the brief ────────────────────────────────────────────────────────────────

def errand_part(brief: str) -> str:
    """The errand itself: from `# Task` down, without the sections the door appends.

    A seated brief carries the house core above the task and the well's recall
    below it; both talk about pull requests and 'done', and neither is the ask.
    The core holds the sender block in its middle, so `# Task` is found first and
    only what follows it is trimmed.
    """
    text = brief or ""
    start = _TASK.search(text)
    if start:
        text = text[start.start():]
    return _APPENDED.split(text, maxsplit=1)[0]


def task_text(brief: str) -> str:
    found = _TASK.search(errand_part(brief))
    return found.group(1).strip() if found else ""


def done_when(brief: str) -> str:
    found = _DONE.search(errand_part(brief))
    return found.group(1).strip() if found else ""


def request_for(brief: str) -> str:
    """The prompt the whole chain reads: the ask and its 'done means', nothing else.

    The seat's brief carries the house core (who to answer, how to report). A
    chain's agents do none of that — the runner reports — so they are not handed it
    (the smithy's own book: `how_to_prompt_for_the_eng.md`).
    """
    task = task_text(brief) or errand_part(brief).strip()
    done = done_when(brief)
    if done and not _DONE.search(task):
        task = f"{task}\n\nDone means: {done}"
    return task + "\n"


def wants_pr(brief: str) -> bool:
    text = errand_part(brief)
    return bool(_WANTS_PR.search(text)) and not _NO_PR.search(text)


def test_command(brief: str) -> str:
    found = _TEST_LINE.search(errand_part(brief))
    return found.group(1).strip() if found else ""


# ── which road ───────────────────────────────────────────────────────────────

def stamped(project: Path, seat_id: str, chain: str, *, env: Mapping[str, str],
            runner: proc.Runner = proc.run) -> bool:
    """Does the tree this errand will work in carry the smithy?"""
    script = f"smidja/{CHAINS[chain].script}"
    standing = paths.project_wt_root(project, env) / seat_id if seat_id else None
    if standing is not None and (standing / ".git").exists():
        return (standing / script).is_file()
    base = worktree_mod.default_base(project, runner=runner)
    return proc.ok(runner(["git", "-C", str(project), "cat-file", "-e", f"{base}:{script}"]))


def choose(brief: str, *, project: Path, seat_id: str, env: Mapping[str, str],
           harness: str = "", work: str = "", pr: str = "", role: str = "",
           chain: str = "sdlc", runner: proc.Runner = proc.run, probe=proc.which) -> tuple[str, str]:
    """The default road for an errand nobody forced: `(factory|pane, why)`."""
    if (env.get("YMIR_FACTORY") or "").lower() == "off":
        return "pane", "YMIR_FACTORY=off"
    if harness and harness != "pi":
        return "pane", f"the caller asked for harness {harness}; the smithy runs pi only"
    if work and work != "build":
        return "pane", f"--work {work} is not a build"
    if pr:
        return "pane", "work on a standing pull request is a pane errand"
    if role == "forseti":
        return "pane", "a judge reviews in a pane"
    if not task_text(brief):
        return "pane", "the brief has no # Task section"
    if not done_when(brief):
        return "pane", "the brief names no testable 'done when'"
    for tool in ("uv", "pi"):
        if not probe(tool):
            return "pane", f"{tool} is not on PATH, so the smithy cannot run here"
    if not stamped(project, seat_id, chain, env=env, runner=runner):
        return "pane", "this project has no stamped smithy (smidja/)"
    return "factory", "a # Task with a testable 'done when' is a build the smithy can earn"


def is_local(model: str) -> bool:
    # RESOLVE, NEVER RESTATE (RULES/07-A; judge of #1028, fifth round): the lane is the house's one classifier, the
    # rule the seat record's model_local is written from, so a run's lane never contradicts its seat.
    return harness.model_is_local(model)


def vault_keys(env: Mapping[str, str]) -> dict[str, str]:
    """provider → the variable pi reads: the operator's file, and nothing else.

    `vault-keys.yaml` is read without a YAML library because the engine is stdlib only: a line per provider,
    `provider: VARIABLE`, comments and blank lines ignored. No file means no table — never a provider this
    code invented, and never one the operator did not name (RULES/07-A).
    """
    keys: dict[str, str] = {}
    try:
        text = paths.ymir_home(env).joinpath(*VAULT_KEYS_FILE).read_text(encoding="utf-8")
    except OSError:
        return keys
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        provider, sep, variable = line.partition(":")
        provider = provider.strip().strip("\"'")
        variable = variable.strip().strip("\"'")
        if sep and provider and variable:
            keys[provider] = variable
    return keys


def lane_env(model: str, *, root: Path, env: Mapping[str, str],
             runner: proc.Runner = proc.run) -> dict[str, str]:
    """`env`, plus the vault key `model`'s provider needs. The key is handed on, never written down."""
    environ = dict(env)
    name = vault_keys(env).get(model.split("/", 1)[0])
    if not name or environ.get(name):
        return environ
    with tempfile.TemporaryDirectory(prefix="hodd-") as tmp:
        out = os.path.join(tmp, "env")
        emitted = runner(["bash", str(root / "bin" / "vault" / "hodd.sh"), "emit", "secrets/platform.env", "--out", out,
                          "--only", name], env=environ)
        try:
            text = Path(out).read_text(encoding="utf-8") if proc.ok(emitted) else ""
        except OSError:
            text = ""
    for line in text.splitlines():
        if line.startswith(f"export {name}="):
            try:
                value = shlex.split(line.split("=", 1)[1])
            except ValueError:
                break
            if value and value[0]:
                environ[name] = value[0]
    return environ


def pick_model(explicit: str, *, root: Path, env: Mapping[str, str],
               runner: proc.Runner = proc.run) -> tuple[str, str]:
    """`(model, where it came from)` — online first, and always one this machine serves.

    An explicit model is judged alone: if this machine cannot serve it the errand
    is refused, never swapped. Otherwise the online lanes (SMIDJA_ONLINE_MODEL,
    the home's default smith) and only when none of them is served, the local
    rail (SMIDJA_LOCAL_MODEL) — and the answer says that it fell back.
    """
    def served(model: str) -> bool:
        environ = lane_env(model, root=root, env=env, runner=runner)
        return proc.ok(runner(["bash", str(root / "bin" / "model" / "catalog.sh"), "--has", model], env=environ))

    if explicit:
        if served(explicit):
            return explicit, "explicit --model"
        raise ValueError(f"this machine does not serve {explicit} (bin/model/catalog.sh --has)")
    candidates = [(env.get("SMIDJA_ONLINE_MODEL", ""), "SMIDJA_ONLINE_MODEL")]
    default = runner(["bash", str(root / "bin" / "fleet" / "agents-config.sh"), "default"], env=dict(env))
    if proc.ok(default):
        candidates.append((proc.out(default).strip(), "the home's default_model"))
    online = [(m, s) for m, s in candidates if m and not is_local(m)]
    local = [(m, s) for m, s in candidates if m and is_local(m)]
    local.append((env.get("SMIDJA_LOCAL_MODEL", ""), "SMIDJA_LOCAL_MODEL"))
    tried = []
    for model, source in online:
        if served(model):
            return model, source
        tried.append(model)
    for model, source in local:
        if model and served(model):
            return model, f"LOCAL FALLBACK from {source}: no online lane served ({', '.join(tried) or 'none named'})"
        if model:
            tried.append(model)
    raise ValueError(
        "no model for the smithy on this machine"
        + (f" (not served: {', '.join(tried)})" if tried else "")
        + " — pass --model provider/id"
    )


# ── the verdict ──────────────────────────────────────────────────────────────

@dataclass
class Verdict:
    passed: bool
    why: list[str] = field(default_factory=list)
    phases: list[dict] = field(default_factory=list)

    def table(self) -> str:
        rows = ["| # | phase | owner | status | gates |", "|---|---|---|---|---|"]
        rows += [f"| {p['seq']} | {p['name']} | {p['owner']} | {p['status']} | {p['gates']} |"
                 for p in self.phases]
        return "\n".join(rows)


def default_db(env: Mapping[str, str]) -> Path:
    explicit = env.get("SMIDJA_DB")
    return Path(explicit).expanduser() if explicit else paths.ymir_home(env) / "smidja" / "smidja.db"


def verdict(db: str | Path, smidja_id: str, chain: str = "sdlc") -> Verdict:
    """Did this run EARN success? Read from its own trace, and fail by default."""
    if not Path(db).is_file():
        return Verdict(False, [f"no trace db at {db}"])
    connection = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
    connection.row_factory = sqlite3.Row
    try:
        session = connection.execute(
            "SELECT status FROM sessions WHERE smidja_id=?", (smidja_id,)).fetchone()
        if session is None:
            return Verdict(False, [f"no run {smidja_id} in the trace"])
        phases = connection.execute(
            "SELECT phase_id, seq, name, owner, status FROM phases WHERE smidja_id=? ORDER BY seq",
            (smidja_id,)).fetchall()
        gates = connection.execute(
            "SELECT phase_id, gate, passed FROM gate_results WHERE smidja_id=? ORDER BY id",
            (smidja_id,)).fetchall()
    finally:
        connection.close()
    # a gate that failed and then passed on a retry counts as its last answer
    last = {(g["phase_id"], g["gate"]): bool(g["passed"]) for g in gates}
    why: list[str] = []
    rows = []
    for phase in phases:
        if "::" in phase["phase_id"]:
            continue  # a subagent's lane belongs to the phase that dispatched it
        mine = [ok for (pid, _), ok in last.items() if pid == phase["phase_id"]]
        # the request phase is owned by the person's login name, and this table goes into public pull requests
        owner = "engineer" if phase["name"] == "request" else phase["owner"]
        rows.append({"seq": phase["seq"], "name": phase["name"], "owner": owner,
                     "status": phase["status"],
                     "gates": f"{sum(mine)}/{len(mine)}" if mine else "—"})
        if phase["status"] != "success":
            why.append(f"phase {phase['name']} is {phase['status']}")
        for (pid, gate), ok in last.items():
            if pid == phase["phase_id"] and not ok:
                why.append(f"gate {gate} failed in phase {phase['name']}")
    for family in CHAINS[chain].required:
        if not any(r["name"] == family or r["name"].startswith(f"{family}_") for r in rows):
            why.append(f"phase {family} never ran")
    if session["status"] != "success":
        why.append(f"the run settled as {session['status']}")
    return Verdict(not why, why, rows)


# ── the seat's side ──────────────────────────────────────────────────────────

def spec_path(state: str | Path, seat_id: str) -> Path:
    return Path(state) / f"{seat_id}.factory.json"


def started_path(state: str | Path, seat_id: str) -> Path:
    return Path(state) / f"{seat_id}.factory.started"


def prepare(roots: paths.Roots, *, seat_id: str, worktree: Path, brief: str, model: str,
            chain: str, env: Mapping[str, str]) -> tuple[str, dict]:
    """Write the run's request and spec; return the pane's command and the record's fields."""
    smidja_id = secrets.token_hex(4)
    data = roots.data / seat_id
    data.mkdir(parents=True, exist_ok=True)
    request = data / "factory-request.md"
    request.write_text(request_for(brief), encoding="utf-8")
    spec = {
        "seat_id": seat_id,
        "smidja_id": smidja_id,
        "chain": chain,
        "model": model,
        "worktree": str(worktree),
        "request": str(request),
        "db": str(default_db(env)),
        "pr": wants_pr(brief),
        "test_command": test_command(brief),
        "root": str(roots.root),
        "lane": "LOCAL rail" if is_local(model) else "online",
    }
    roots.state.mkdir(parents=True, exist_ok=True)
    started_path(roots.state, seat_id).unlink(missing_ok=True)
    spec_path(roots.state, seat_id).write_text(json.dumps(spec, indent=2), encoding="utf-8")
    code = Path(__file__).resolve().parents[1]
    command = (
        f"env PYTHONPATH={proc.shell_quote(str(code))} {proc.shell_quote(sys.executable)} "
        f"-m ymir_runtime factory run {proc.shell_quote(seat_id)} --state {proc.shell_quote(str(roots.state))}"
    )
    fields = {"road": "factory", "factory": chain, "smidja_id": smidja_id, "smidja_db": spec["db"]}
    return command, fields


def wait_started(state: Path, seat_id: str, *, seconds: float, sleep=time.sleep) -> bool:
    """The factory seat's proof: the runner itself says it is up."""
    deadline = time.monotonic() + seconds
    while True:
        if started_path(state, seat_id).is_file():
            return True
        if time.monotonic() >= deadline:
            return False
        sleep(0.5)


# ── the run ──────────────────────────────────────────────────────────────────

def _phase_now(db: str, smidja_id: str) -> str:
    try:
        connection = sqlite3.connect(f"file:{db}?mode=ro", uri=True)
        try:
            row = connection.execute(
                "SELECT name, status FROM phases WHERE smidja_id=? AND instr(phase_id,'::')=0 "
                "ORDER BY seq DESC LIMIT 1", (smidja_id,)).fetchone()
        finally:
            connection.close()
    except sqlite3.Error:
        return ""
    return f"{row[0]} {row[1]}" if row else ""


def _branch(worktree: Path, seat_id: str, runner: proc.Runner) -> str:
    """The engine's worktrees are detached; the chain commits, so give it a branch."""
    current = proc.out(runner(["git", "-C", str(worktree), "branch", "--show-current"])).strip()
    if current:
        return current
    name = f"eindri/{seat_id}"
    made = runner(["git", "-C", str(worktree), "switch", "-c", name])
    if not proc.ok(made):
        raise RuntimeError(f"could not cut {name}: {(made.stderr or '').strip()}")
    return name


def _open_pr(spec: dict, branch: str, result: Verdict, runner: proc.Runner) -> str:
    worktree = spec["worktree"]
    pushed = runner(["git", "-C", worktree, "push", "-u", "origin", branch])
    if not proc.ok(pushed):
        raise RuntimeError(f"push of {branch} failed: {(pushed.stderr or '').strip()[-600:]}")
    subjects = proc.out(runner(["git", "-C", worktree, "log", "--format=%s", "origin/HEAD..HEAD"])).splitlines()
    # the chain commits plan, code, write-up in that order; the code's subject names the change
    title = subjects[-2] if len(subjects) > 1 else (subjects[0] if subjects else f"factory: {spec['seat_id']}")
    body = f"Smíðja `{spec['chain']}` run `{spec['smidja_id']}`. Every phase green:\n\n{result.table()}\n"
    made = runner(["bash", "-c", f"cd {shlex.quote(worktree)} && gh pr create --head {shlex.quote(branch)} "
                                 f"--title {shlex.quote(title)} --body {shlex.quote(body)}"])
    url = re.search(r"https://github\.com/\S+/pull/\d+", proc.out(made))
    if not proc.ok(made) or not url:
        raise RuntimeError(f"gh pr create failed: {(made.stderr or '').strip()[-600:]}")
    return url.group(0)


# ── what the operator is told ───────────────────────────────────────────────

def _gist(spec: dict) -> str:
    try:
        text = Path(spec["request"]).read_text(encoding="utf-8")
    except OSError:
        return spec["seat_id"]
    first = next((line.strip() for line in text.splitlines() if line.strip()), spec["seat_id"])
    first = first.replace("`", "").split(". ")[0].rstrip(".")
    return first if len(first) <= 70 else first[:69].rsplit(" ", 1)[0] + "…"


def table_path(spec: dict) -> Path:
    return Path(spec["request"]).with_name("phase-table.md")


def _write_table(spec: dict, headline: str, result: Verdict) -> None:
    """The page a toast opens. Plain reading; nothing on it runs anything."""
    why = "".join(f"- {line}\n" for line in result.why) if result.why else ""
    table_path(spec).write_text(
        f"# {headline}\n\nErrand `{spec['seat_id']}` · Smíðja run `{spec['smidja_id']}` · "
        f"model `{spec['model']}` ({spec.get('lane', 'online')})\n\n{result.table()}\n"
        + (f"\nNot done yet:\n\n{why}" if why else ""),
        encoding="utf-8",
    )


def _tell(spec: dict, event: str, headline: str, result: Verdict, env: Mapping[str, str],
          runner: proc.Runner) -> None:
    """One toast in plain words; its click OPENS the phase table and starts nothing."""
    _write_table(spec, headline, result)
    door = Path(spec.get("root") or Path(__file__).resolve().parents[2]) / "bin" / "notify" / "send.sh"
    runner(["bash", str(door), "--source", "errand", "--severity", "MEDIUM",
            "--key", f"factory-{spec['seat_id']}-{event}", "--target", f"file:{table_path(spec)}",
            "--message", f"{headline}; click opens its phase table"], env=dict(env))


def _acclaim(spec: dict, state: Path, terminal: str, line: str, env: Mapping[str, str],
             runner: proc.Runner) -> bool:
    door = Path(__file__).resolve().parents[2] / "bin" / "agents" / "eindri-acclaim.sh"
    argv = ["bash", str(door), spec["seat_id"], spec["worktree"], "--terminal", terminal, "--line", line]
    if terminal == "done":
        code = Path(__file__).resolve().parents[1]
        argv += ["--evidence",
                 f"PYTHONPATH={shlex.quote(str(code))} {shlex.quote(sys.executable)} -m ymir_runtime factory "
                 f"verdict {spec['smidja_id']} --db {shlex.quote(spec['db'])} --chain {spec['chain']}"]
    environ = dict(env)
    environ["BROKK_STATE_OVERRIDE"] = str(state)   # the house's shelf, not the pane's private one
    done = runner(argv, env=environ)
    print(proc.out(done))
    if not proc.ok(done):
        print((done.stderr or "").strip(), file=sys.stderr)
    return proc.ok(done)


def run_env(spec: dict, env: Mapping[str, str]) -> dict[str, str]:
    environ = dict(env)
    environ.update({
        "SMIDJA_DB": spec["db"],
        "SMIDJA_DATA_DIR": str(Path(spec["db"]).parent),
        "SMIDJA_ONLINE_MODEL": spec["model"],
        "SMIDJA_RUN_ID": spec["smidja_id"],
        "PYTHONUNBUFFERED": "1",
    })
    # a turn the online model cannot take may fall to the local rail, if this seat names one;
    # never to a provider the operator did not choose (the smithy's trace logs the swap)
    environ.setdefault("SMIDJA_FALLBACK_MODEL_PI", env.get("SMIDJA_LOCAL_MODEL", ""))
    if spec.get("test_command"):
        environ["SMIDJA_TEST_CMD"] = spec["test_command"]
    return environ


def run(seat_id: str, state: Path, *, env: Mapping[str, str] | None = None,
        runner: proc.Runner = proc.run, launch=subprocess.Popen, poll: float = 10.0) -> int:
    """Run the seat's chain to its end and report what the TRACE says happened."""
    environ = dict(env) if env is not None else dict(os.environ)
    spec = json.loads(spec_path(state, seat_id).read_text(encoding="utf-8"))
    worktree = Path(spec["worktree"])
    smidja_id = spec["smidja_id"]
    started_path(state, seat_id).write_text(f"{os.getpid()}\n", encoding="utf-8")
    try:
        branch = _branch(worktree, seat_id, runner)
        argv = ["uv", "run", f"smidja/{CHAINS[spec['chain']].script}", spec["request"],
                "--config", CONFIG, "--smidja-id", smidja_id]
        root = Path(spec.get("root") or Path(__file__).resolve().parents[2])
        heartbeat.append(state, seat_id, f"working: factory {smidja_id} — model {spec['model']} "
                                         f"on the {spec.get('lane', 'online')} lane")
        child = launch(argv, cwd=str(worktree),
                       env=run_env(spec, lane_env(spec["model"], root=root, env=environ, runner=runner)))
        _tell(spec, "started", f"Smiðja run started: {_gist(spec)}", verdict(spec["db"], smidja_id, spec["chain"]),
              environ, runner)
        seen, beat = "", time.monotonic()
        while child.poll() is None:
            now = _phase_now(spec["db"], smidja_id)
            if now != seen or time.monotonic() - beat > 600:
                seen, beat = now, time.monotonic()
                heartbeat.append(state, seat_id, f"working: factory {smidja_id} — {now or 'starting'}")
                _write_table(spec, f"Smiðja run in progress: {_gist(spec)}",
                             verdict(spec["db"], smidja_id, spec["chain"]))
            time.sleep(poll)
        result = verdict(spec["db"], smidja_id, spec["chain"])
        print(result.table())
        if not result.passed:
            _tell(spec, "failed", f"Smiðja run failed ({result.why[0]}): {_gist(spec)}", result, environ, runner)
            line = f"factory {spec['chain']} run {smidja_id} did not earn success: {'; '.join(result.why[:4])}"
            _acclaim(spec, state, "failed", line, environ, runner)
            return 1
        if spec.get("pr"):
            url = _open_pr(spec, branch, result, runner)
            delivered = f"opened PR {url}"
        else:
            delivered = f"committed on {branch}, not pushed"
        _tell(spec, "passed", f"Smiðja run passed every phase: {_gist(spec)}", result, environ, runner)
        line = (f"factory {spec['chain']} run {smidja_id}: all {len(result.phases)} phases green — {delivered}")
        return 0 if _acclaim(spec, state, "done", line, environ, runner) else 1
    except Exception as exc:  # noqa: BLE001 - a runner that dies silently is a seat nobody hears from
        try:
            _tell(spec, "failed", f"Smiðja run stopped on an error: {_gist(spec)}",
                  verdict(spec["db"], smidja_id, spec["chain"]), environ, runner)
        except OSError:
            pass
        _acclaim(spec, state, "failed", f"factory run {smidja_id} stopped: {exc}", environ, runner)
        return 1


# ── the door ─────────────────────────────────────────────────────────────────

def main(argv: Sequence[str], *, env: Mapping[str, str] | None = None,
         runner: proc.Runner = proc.run, probe=proc.which) -> int:
    environ = dict(env) if env is not None else dict(os.environ)
    parser = argparse.ArgumentParser(prog="ymir_runtime factory", description="the Smiðja road")
    sub = parser.add_subparsers(dest="verb", required=True)
    pick = sub.add_parser("choose", help="which road does this brief take?")
    pick.add_argument("--project", required=True)
    pick.add_argument("--id", default="")
    pick.add_argument("--brief-text", default="")
    pick.add_argument("--harness", default="")
    pick.add_argument("--work", default="")
    pick.add_argument("--pr", default="")
    pick.add_argument("--role", default="")
    go = sub.add_parser("run", help="run a seated factory errand (the pane's command)")
    go.add_argument("seat_id")
    go.add_argument("--state", required=True)
    judge = sub.add_parser("verdict", help="exit 0 only when the run earned success")
    judge.add_argument("smidja_id")
    judge.add_argument("--db", default="")
    judge.add_argument("--chain", default="sdlc", choices=sorted(CHAINS))
    judge.add_argument("--json", dest="as_json", action="store_true",
                       help="print one JSON object instead of the table")
    args = parser.parse_args(list(argv))

    if args.verb == "run":
        return run(args.seat_id, Path(args.state), env=environ, runner=runner)
    if args.verb == "verdict":
        result = verdict(args.db or default_db(environ), args.smidja_id, args.chain)
        code = 0 if result.passed else 1
        if args.as_json:
            print(json.dumps({"smidja_id": args.smidja_id, "passed": result.passed,
                              "why": result.why, "phases": result.phases}))
            return code
        print(result.table())
        print("verdict: success" if result.passed else "verdict: FAIL — " + "; ".join(result.why))
        return code
    road, why = choose(args.brief_text, project=Path(args.project), seat_id=args.id, env=environ,
                       harness=args.harness, work=args.work, pr=args.pr, role=args.role,
                       runner=runner, probe=probe)
    print(f"{road}\t{why}")
    return 0
