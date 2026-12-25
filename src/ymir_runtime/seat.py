"""seat(errand) -> seat_id — the one verb that puts an errand in the world.

Everything a seat needs is hidden behind this call: the Yggdrasil worktree, the
harness and its model, the backend pane, the task record, and the heartbeat
baseline. Two steps the old road takes are NOT yet owned here, and the record
says so plainly rather than pretending otherwise:

  · pre-dispatch well recall IS done (best effort, exactly as the old door)
  · the Utgard sandbox is NOT launched — a declared utgard is refused, and the
    caller keeps the old road until the sandbox module's own phase

A refusal is `EngineRefusal`, which is the strangler's hinge: the adapters catch
it, say why, and run the road they already had.
"""

from __future__ import annotations

import os
import random
import re
import time
from dataclasses import asdict, dataclass, field, replace
from pathlib import Path
from typing import Any, Mapping

from . import lifecycle as lifecycle_mod
from . import reseat as reseat_mod
from . import backend as backend_mod
from . import allow, container, factory as factory_mod, harness, heartbeat, paths, proc, worktree as worktree_mod
from .errors import EngineError, EngineRefusal, NoHelm

SAFE_ID = re.compile(r"^[A-Za-z0-9._-]+$")
KINDS = ("ship", "scout")
MODES = ("direct-PR", "local-only", "no-mistakes", "scout")
ISOLATIONS = ("auto", "herdr", "utgard", "on", "off")
ENGINE_ID = "ymir_runtime/phase1"

_TASK_SECTION_END = re.compile(r"^# (Delivery contract|Setup|Rules)")
_VERDICT_ROW = re.compile(r'"([^"]*)","([^"]*)"')
_LEADING_STAMP = re.compile(r"\A\s*((?:\[(?:reply )?from [^\]\n]*\][ \t]*)+)\n*")


def task_section(brief: str) -> str:
    """The brief's `# Task` text — the errand itself, as the old door reads it."""
    collected: list[str] = []
    inside = False
    for line in brief.splitlines():
        if line.startswith("# Task"):
            inside = True
            continue
        if inside and _TASK_SECTION_END.match(line):
            break
        if inside and line and not line.startswith("#"):
            collected.append(line)
    return "\n".join(collected)[:1500].strip()


def _worth_a_smith(roots: paths.Roots, brief_text: str, runner: proc.Runner) -> tuple[str, str]:
    """The first law, consulted through the door that owns the heuristic.

    The engine does not keep a second copy of "is this worth a smith": it asks
    `bin/seat/herdr-run.sh worth-a-smith`, the same door the old road asks. The two
    guards the old door adds before asking are kept here because they are about
    the BRIEF, not the heuristic.
    """
    text = task_section(brief_text)
    if "{TASK}" in text:
        return "no", "the brief still carries the unfilled {TASK} errand text — write the errand into the brief before dispatch"
    if len(text) <= 1:
        return "no", "the brief has no # Task section to judge — fill the errand before dispatch"
    # The door moved in the restructure (bin/herdr-run.sh -> bin/seat/herdr-run.sh)
    # and this line did not follow: the engine answered "no worth-a-smith door on
    # this machine" and dispatched on the brief alone, silently, for every errand
    # (measured 2026-10-24). Resolve the current path first, keep the old one as a
    # fallback so a pre-restructure checkout still answers.
    door = roots.root / "bin" / "seat" / "herdr-run.sh"
    if not door.is_file():
        door = roots.root / "bin" / "herdr-run.sh"
    if door.is_file():
        result = runner([str(door), "worth-a-smith", text])
        row = _VERDICT_ROW.search(proc.out(result))
        if row:
            verdict, why = row.group(1), row.group(2)
            if verdict in ("yes", "no"):
                return verdict, why
        return "yes", "worth-a-smith verdict unreadable; dispatching on the brief"
    return "yes", "no worth-a-smith door on this machine; dispatching on the brief"


@dataclass(frozen=True)
class Errand:
    """What a caller hands the engine. Plain data; no behaviour, no defaults
    hidden in the caller."""

    task_id: str
    project_dir: str
    request: str = ""
    kind: str = "ship"
    mode: str = "direct-PR"
    delivery: str = ""
    yolo: str = "off"
    harness: str = ""
    model: str = ""
    effort: str = ""
    backend: str = ""
    isolation: str = "auto"
    brief: str = ""
    lock: str = ""
    force: bool = False
    role: str = ""
    sender: str = ""
    #: a Smiðja chain name (`sdlc`): the errand is seated AS a factory run, not a pane agent
    factory: str = ""
    worth_a_smith: str = "unknown"
    worth_why: str = "not consulted by the engine"
    extra: Mapping[str, str] = field(default_factory=dict)

    @classmethod
    def coerce(cls, value: "Errand | Mapping[str, Any]") -> "Errand":
        if isinstance(value, cls):
            return value
        if isinstance(value, Mapping):
            known = {f for f in cls.__dataclass_fields__ if f != "extra"}
            data = {k: v for k, v in value.items() if k in known}
            rest = {k: str(v) for k, v in value.items() if k not in known}
            return cls(**data, extra=rest)
        raise TypeError("seat() takes an Errand or a mapping")


def _slug(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")


def _bearings(
    roots: paths.Roots, project_dir: str, *, runner: proc.Runner, seat_id: str = "", sender: str = ""
) -> str:
    """The Bearings section every brief carries (plan 291 part 2).

    ONE implementation is asked for it — `bin/agents/eindri-bearings.sh` — so the shell road and
    this one can never print two different cores. A door that cannot answer is SAID here, never
    silently dropped: a brief without its core is a brief nobody can check.
    """
    door = roots.root / "bin" / "agents" / "eindri-bearings.sh"
    if not door.is_file():
        return ("## Bearings\n\n> The bearings door is missing (`bin/agents/eindri-bearings.sh`), so this "
                "brief carries no core, no records and no map. The seat is recorded with that fault.")
    argv = [str(door), str(project_dir)]
    if seat_id:
        argv += ["--errand", seat_id] + (["--sender", sender] if sender else [])
    result = runner(argv)
    out = proc.out(result) if proc.ok(result) else ""
    if not out.strip():
        return ("## Bearings\n\n> The bearings could not be read from `bin/agents/eindri-bearings.sh` for "
                f"`{project_dir}`. The brief goes out without its core, and that is recorded.")
    return out.strip()


def _sender_door() -> Path:
    # The door ships beside the engine, so the engine finds it from its OWN tree.
    return Path(__file__).resolve().parents[2] / "bin" / "agents" / "sender.sh"


def _sender_for(errand: "Errand", brief_text: str, *, runner: proc.Runner) -> str:
    """Who sent this errand (plan 381). A turn with no stamp reads as the operator's own, so there is always one.

    The caller's `sender` first; else the stamp already leading the brief; else `bin/agents/sender.sh`, which
    names the dispatching session. A door that cannot answer still gets a script's stamp, never none.
    """
    if errand.sender:
        return errand.sender
    # only a `[from …]` stamp names a sender: a `[reply from …]` line is an answer, never a dispatch
    held = _LEADING_STAMP.match(brief_text or "")
    if held and held.group(1).startswith("[from "):
        return held.group(1)[len("[from "):].split("]", 1)[0]
    # empty stdin: a dispatch typed at a terminal must not be stamped as a person's own line
    result = runner(["bash", str(_sender_door()), "origin"], input_text="")
    origin = proc.out(result) if proc.ok(result) else ""
    node = os.uname().nodename.split(".")[0]
    return origin or f"script ymir-engine · arm {node} · {node}"


_DELIVERY_MODES = {"report", "branch", "push", "merge"}


def _delivery_mode(kind: str, mode: str, delivery: str, brief_text: str, roots: "paths.Roots",
                   runner: proc.Runner) -> str:
    """The errand's delivery mode (plan 441): explicit, then scout, then brief words, then the legacy mode."""
    if delivery in _DELIVERY_MODES:
        return delivery
    if kind == "scout":
        return "report"
    if mode in ("local-only", "batch"):
        return "branch"
    door = roots.root / "bin" / "agents" / "delivery-mode.sh"
    if door.is_file():
        res = runner(["bash", str(door), "infer", "-"], input_text=brief_text or "")
        if proc.ok(res):
            got = (proc.out(res) or "").strip()
            if got in _DELIVERY_MODES:
                return got
    if mode in ("direct-PR", "no-mistakes"):
        return "push"
    return "branch"


def _prompt_for(
    roots: paths.Roots,
    errand: Errand,
    seat_id: str,
    brief_text: str,
    *,
    sender: str = "",
    runner: proc.Runner,
) -> tuple[Path, str]:
    """Write `data/<id>/prompt.md`: the sender's stamp, the bearings, the brief, and the well's recall."""
    sender = sender or _sender_for(errand, brief_text, runner=runner)
    data_dir = roots.data / seat_id
    data_dir.mkdir(parents=True, exist_ok=True)
    prompt = data_dir / "prompt.md"
    # The well is read before work (plan 350 E) through the ONE recall door both roads ask. The old
    # call named `bin/mimir.sh`, which does not exist, so no engine brief ever carried a recall.
    recalled = ""
    well = roots.root / "bin" / "records" / "well-brief.sh"
    if well.is_file() and "<!-- well-recall:v1 -->" not in brief_text:
        recall = runner([str(well), brief_text or seat_id])
        if proc.ok(recall):
            recalled = (recall.stdout or "").strip()
    body = brief_text.rstrip("\n") + "\n"
    # A stamp the brief already leads with is set aside, so the bearings cannot push it down.
    held = _LEADING_STAMP.match(body)
    if held and not held.group(1).startswith("[from "):
        held = None  # a reply stamp is not the sender's: it stays in the brief, under the sender's own
    if held:
        body = body[held.end():]
    # The bearings are PREPENDED, so they are read before the errand — and only when the brief does
    # not already carry them (eindri-start.sh adds the same section on the ordinary road).
    if "eindri-bearings:v1" not in body:
        carried = _bearings(roots, str(errand.project_dir or roots.root), runner=runner,
                            seat_id=seat_id, sender=sender)
        body = carried + "\n\n---\n\n" + body
    if "eindri-sender:v1" not in body:
        told = runner(["bash", str(_sender_door()), "block", seat_id, "--sender", sender])
        section = proc.out(told) if proc.ok(told) else ""
        if "eindri-sender:v1" in section:
            body += "\n\n---\n\n" + section.strip() + "\n"
    if recalled:
        body += "\n\n---\n\n" + recalled + "\n"
    # The brief's own stamp stays when it names the sender; a named sender that differs replaces it.
    stamp = held.group(1).rstrip() if held and not errand.sender else f"[from {sender}]"
    body = f"{stamp}\n{body}"
    prompt.write_text(body, encoding="utf-8")
    return prompt, body


def _launch_script(
    roots: paths.Roots,
    seat_id: str,
    launch_cwd: Path,
    launch_cmd: str,
    *,
    lock: str = "",
    delivery: str = "",
    smith_bin: str = "",
) -> Path:
    state = roots.state
    state.mkdir(parents=True, exist_ok=True)
    script = state / f"{seat_id}.launch.sh"
    inner = launch_cmd
    if lock:
        inner = f"exec {proc.shell_quote(lock)} bash -c {proc.shell_quote(launch_cmd)}"
    elif not launch_cmd.startswith("exec "):
        inner = f"exec {launch_cmd}"
    env_lines = ""
    if delivery or smith_bin:
        parts = []
        if delivery:
            parts += [f"YMIR_ERRAND_ID={proc.shell_quote(seat_id)}",
                      f"YMIR_SMITH={proc.shell_quote(seat_id)}",
                      f"YMIR_DELIVERY_MODE={proc.shell_quote(delivery)}"]
        if smith_bin:
            parts.append(f"PATH={proc.shell_quote(smith_bin)}:$PATH")
        env_lines = "export " + " ".join(parts) + "\n"
    script.write_text(
        "#!/usr/bin/env bash\nset -eu\n"
        f"cd {proc.shell_quote(str(launch_cwd))}\n"
        f"{env_lines}"
        f"{inner}\n",
        encoding="utf-8",
    )
    script.chmod(0o755)
    return script


def _prove_seat(
    roots,
    placed,
    launch_cwd: Path,
    *,
    runner: proc.Runner = proc.run,
    env: Mapping[str, str] | None = None,
) -> tuple[str, str, str]:
    """Ask the proof door where the agent stands: `(pane, state, note)`.

    An unproven seat returns empty values — the caller records `seat=no` and keeps
    the pane it chose, so the record says exactly what was and was not seen.
    """
    environ = dict(env) if env is not None else dict(os.environ)
    # The door ships beside the engine, so the engine finds it from its OWN tree —
    # never from whichever repo the errand happens to work in.
    door = Path(__file__).resolve().parents[2] / "bin" / "seat" / "seat-prove.sh"
    if not door.is_file():
        return placed.target, "unchecked", "bin/seat/seat-prove.sh is missing — the seat was not proved"
    # THE WAIT IS THE DOOR'S OWN DEFAULT — 60 seconds, and it is not repeated here.
    # Measured 2026-11-10: 25 s was shorter than a pi boot on a loaded rail, so a live
    # seat was read as `no agent`, the errand recorded failed (`seat=no`), the arm was
    # never armed and the brief was never delivered. `--settle` rides ONLY when the
    # operator set YMIR_SEAT_SETTLE, so there is one shipped number, in one file.
    settle = environ.get("YMIR_SEAT_SETTLE", "")
    argv = [str(door), placed.target, str(launch_cwd), "--backend", placed.backend]
    if settle:
        argv += ["--settle", settle]
    completed = runner(argv)
    if not proc.ok(completed):
        lines = (completed.stderr or "").strip().splitlines()
        return "", (lines[-1] if lines else "unproven"), ""
    line = (completed.stdout or "").strip().splitlines()
    fields = (line[0] if line else "").split("\t")
    pane = fields[0] if fields else ""
    state = fields[1] if len(fields) > 1 else "unknown"
    if not pane:
        # A door that exits 0 and names no pane has proved NOTHING; a green that
        # carries no evidence is the false green this house has paid for twice.
        return "", "unproven", ""
    note = ""
    for extra in (completed.stderr or "").strip().splitlines():
        if "not in the pane" in extra:
            note = extra.split("seat-prove: ", 1)[-1]
    return pane or placed.target, state or "unknown", note


def _seat_wake(
    roots,
    seat_id: str,
    kind: str,
    pane: str,
    worktree: str,
    why: str,
    environ: Mapping[str, str],
    runner: proc.Runner,
) -> None:
    """Tell the ARM, not a desktop: write the durable wake (bin/seat/seat-wake.sh).

    ONE helper for both seat roads. Best effort by design — a wake that fails must never
    turn a seat failure into a different failure, so a missing door or a broken queue costs
    nothing here and everything is already in the status line and the record.
    """
    door = Path(__file__).resolve().parents[2] / "bin" / "seat" / "seat-wake.sh"
    if not door.is_file():
        return
    aw = dict(environ)
    aw.setdefault("BROKK_STATE_OVERRIDE", str(roots.state))
    try:
        runner([str(door), seat_id, kind, "--pane", pane or "", "--worktree", worktree or "",
                "--why", why or ""], env=aw)
    except Exception:  # noqa: BLE001 - the wake is a courtesy the record already carries
        pass


def _read_lease(lease_path: Path) -> dict[str, str]:
    """The arm lease as a mapping — `pid= starttime= gen= … state=` tokens.

    The same token grammar `bin/pi/syn-watch-arm.sh`'s `lease_part` reads, and the
    engine's `watch.read_lease`: whitespace-separated `key=value`, last value wins.
    """
    values: dict[str, str] = {}
    try:
        text = lease_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return values
    for token in text.split():
        key, separator, value = token.partition("=")
        if separator:
            values[key] = value
    return values


def _real(path: Path | str) -> str:
    """A shelf compared by where it LANDS — `<tree>/state` is often a pointer to the home's."""
    try:
        return os.path.realpath(os.path.expanduser(str(path)))
    except (OSError, ValueError):
        return str(path)


def arm_shelf(environ: Mapping[str, str]) -> Path:
    """The shelf the arm watches: `$YMIR_STATE_DIR` → `<home>/state` (hoard_state_dir).

    Deliberately NOT `BROKK_STATE_OVERRIDE`: that variable is a seat's PRIVATE state
    (einherjar-spawn sets it for every worker), and the arm never reads it. This is the
    Python twin of `bin/pi/syn-watch-arm.sh`'s resolution, so both halves name one shelf.
    """
    explicit = environ.get("YMIR_STATE_DIR")
    if explicit:
        return Path(explicit).expanduser()
    return paths.ymir_home(environ) / "state"


def _helm_gate(
    roots,
    environ: Mapping[str, str],
    *,
    now: float | None = None,
    stat_reader=proc._proc_stat,
) -> dict[str, str]:
    """Refuse a seat born with no LIVE helm — the errand would have nobody to tell.

    Plan 257 H1. The tests are the arm's own doors: a lease that exists, whose `state=` is
    this house, whose pid is live AND whose starttime still matches (pid reuse is not a
    helm), and whose heartbeat is inside `BROKK_WATCH_HEARTBEAT_STALE_SECONDS` (default 60).
    H2: the lease is the AUTHORITY for where the errand's record lives — its `state=` must
    be a shelf that exists and can be written, or the seat is refused rather than seated
    into a shelf nobody reads (Rule 25: a clean refusal, never a silent half-seat).

    `YMIR_DISPATCH_NO_HELM=1` is the loud, RECORDED override — the meta keeps the fact so
    an orphan errand can always be found afterwards.

    Returns the helm facts to record in the seat meta (`helm_pid`, `helm_gen`,
    `helm_state`, and `helm_bypass` when the override was used).
    """
    if environ.get("YMIR_DISPATCH_NO_HELM", "") == "1":
        return {
            "helm_pid": "",
            "helm_gen": "",
            "helm_state": "",
            "helm_bypass": "YMIR_DISPATCH_NO_HELM=1",
        }

    shelf = arm_shelf(environ)
    candidates: list[Path] = []
    for place in (roots.state, shelf):
        lease_path = Path(place) / ".arm.lease"
        if all(_real(lease_path) != _real(seen) for seen in candidates):
            candidates.append(lease_path)
    lease: dict[str, str] = {}
    lease_path = candidates[0]
    for candidate in candidates:
        lease = _read_lease(candidate)
        if lease:
            lease_path = candidate
            break

    override = "or set YMIR_DISPATCH_NO_HELM=1 to dispatch without one (it is recorded in the meta)"
    if not lease:
        looked = " or ".join(str(c) for c in candidates)
        raise NoHelm(
            f"no helm, no errand — no arm lease at {looked}",
            f"seat a helm first (bin/pi/syn-watch-arm.sh --restart from a session, or bin/pi/syn-watch.sh start), {override}",
        )

    leased_state = lease.get("state", "")
    house = {_real(roots.state), _real(shelf)}
    if not leased_state or _real(leased_state) not in house:
        raise NoHelm(
            f"no helm, no errand — the arm lease at {lease_path} names state={leased_state or 'missing'}, "
            f"which is not this house ({roots.state})",
            f"seat from the house the arm watches, {override}",
        )

    pid = lease.get("pid", "")
    starttime = lease.get("starttime", "")
    if not pid.isdigit() or not starttime or not proc.pid_alive(pid, starttime, stat_reader=stat_reader):
        raise NoHelm(
            f"no helm, no errand — lease pid {pid or 'missing'} is not alive with its recorded "
            f"starttime {starttime or 'missing'} (a reused pid is not a helm)",
            f"re-seat the arm (bin/pi/syn-watch.sh restart), {override}",
        )

    try:
        stale = int(environ.get("BROKK_WATCH_HEARTBEAT_STALE_SECONDS", "60"))
    except (TypeError, ValueError):
        stale = 60
    if stale <= 0:
        stale = 60
    moment = int(now if now is not None else time.time())
    beat = lease.get("heartbeat", "")
    if not beat.isdigit():
        raise NoHelm(
            f"no helm, no errand — the arm lease at {lease_path} carries no heartbeat",
            f"re-seat the arm (bin/pi/syn-watch.sh restart), {override}",
        )
    if moment - int(beat) > stale:
        raise NoHelm(
            f"no helm, no errand — the arm heartbeat is stale ({moment - int(beat)}s > {stale}s)",
            f"re-seat the arm (bin/pi/syn-watch.sh restart), {override}",
        )

    record_root = Path(leased_state)
    if not record_root.is_dir() or not os.access(record_root, os.W_OK):
        raise NoHelm(
            f"no helm, no errand — the arm's shelf {record_root} is unreachable (missing or not writable)",
            "mend the home's state directory, then seat again",
        )

    return {
        "helm_pid": pid,
        "helm_gen": lease.get("gen", ""),
        "helm_state": leased_state,
    }


def seat(
    errand: "Errand | Mapping[str, Any]",
    *,
    runner: proc.Runner = proc.run,
    env: Mapping[str, str] | None = None,
    probe=proc.which,
    now: float | None = None,
    stat_reader=proc._proc_stat,
) -> str:
    """Seat one errand end to end and return its seat id."""
    errand = Errand.coerce(errand)
    environ = dict(env) if env is not None else dict(os.environ)
    roots = paths.resolve(environ)

    seat_id = (errand.task_id or "").strip()
    if not seat_id or not SAFE_ID.match(seat_id):
        raise EngineRefusal(
            f"unsafe task id '{errand.task_id}' — ids match [A-Za-z0-9._-]+",
            "pass a slug id (letters, digits, dot, dash, underscore)",
        )

    project = Path(errand.project_dir).expanduser()
    if not project.is_dir():
        raise EngineRefusal(
            f"project directory not found: {project}",
            "pass an existing git working tree as <project-dir>",
        )

    # H1 · the gate, in the door that actually seats (plan 257). Refuse BEFORE anything
    # is created when no live helm is held. H2 · the record root is the lease's own
    # `state=` — the shelf the arm reads — never a tree default, so a seat never writes
    # where nobody is looking. The override is recorded, never silent.
    helm = _helm_gate(roots, environ, now=now, stat_reader=stat_reader)
    if helm.get("helm_state"):
        roots = replace(roots, state=Path(helm["helm_state"]))

    state, data, config = roots.state, roots.data, roots.config

    if heartbeat.meta_path(state, seat_id).exists():
        raise EngineRefusal(
            f"a seat record already stands for '{seat_id}' at {heartbeat.meta_path(state, seat_id)}",
            "stop it first, or relaunch it through bin/agents/einherjar-spawn.sh --relaunch",
        )

    brief_path = Path(errand.brief).expanduser() if errand.brief else data / seat_id / "brief.md"
    brief_text = ""
    if brief_path.is_file():
        brief_text = brief_path.read_text(encoding="utf-8", errors="replace")
    elif errand.request:
        brief_text = errand.request

    declared, declared_reason = container.declared_from_brief(brief_text)
    override = ""
    if errand.isolation in ("herdr", "utgard"):
        declared, declared_reason = errand.isolation, "explicit --isolation"
    elif errand.isolation in ("on", "off"):
        override = errand.isolation
        if errand.isolation == "on":
            declared, declared_reason = "utgard", "explicit --isolation on"

    plan = container.plan(
        declared=declared,
        reason=declared_reason,
        override=override,
        env=environ,
        runner=runner,
        probe=probe,
    )
    if not plan.supported:
        raise EngineRefusal(plan.refusal, "bin/agents/einherjar-spawn.sh keeps this road until the sandbox module owns it")

    if errand.factory:
        errand = _factory_errand(roots, errand, seat_id, project, brief_text, environ, runner)
    asking = _asking_runner(roots, errand, environ, runner) if errand.factory else runner

    try:
        selection = harness.resolve(
            harness=errand.harness,
            model=errand.model,
            effort=errand.effort,
            config_dir=config,
            env=environ,
            runner=asking,
        )
    except ValueError as exc:
        raise EngineRefusal(str(exc), "pass an explicit --model provider/model that this machine serves") from exc

    # The allow-list (2026-11-12): only the models this operator approved may run as an
    # Eindri. A refusal is an EngineError, not the strangler's hinge — the old road must
    # not run a model the list refused. It is asked before the worktree is made.
    # A kind the home names was already judged by its adapter's launcher in harness.resolve (the catalogue and the
    # allow-list, the same doors): its model is not a `provider/model` token this list could read.
    if not selection.is_raw and not selection.adapter:
        verdict = allow.enforce(selection.model, harness=selection.name, task=seat_id, env=environ)
        if not verdict.ok:
            raise EngineError(
                f"refused: {verdict.reason}" + (f" (remedy: {verdict.remedy})" if verdict.remedy else "")
            )
        if verdict.model and verdict.model != selection.model:
            selection = replace(
                selection,
                model=verdict.model,
                model_provenance=f"{selection.model_provenance or 'the harness default'} -> the allow-list ({verdict.rule or verdict.verdict})",
            )
        elif verdict.verdict == "granted":
            selection = replace(selection, model_provenance=f"{selection.model_provenance} · granted ({verdict.rule})")

    try:
        tree = worktree_mod.ensure(seat_id, project, paths.project_wt_root(project, environ), runner=runner)
    except Exception as exc:  # noqa: BLE001 - the caller must see the plain why
        raise EngineRefusal(str(exc), "check the project worktree and the .yggdrasil root") from exc
    # HOOKS SEATED AT SEAT TIME (plan 441): the worktree and the project checkout carry gates before the
    # worker exists. A checkout that ships no .githooks gets Ymir's worker hooks in its worktree config.
    hooks_door = roots.root / "bin" / "gates" / "hooks-seated.sh"
    if hooks_door.is_file():
        hs = runner(["bash", str(hooks_door), "--seat", str(tree.path), "--ymir", str(roots.root)])
        if proc.ok(hs):
            hc = runner(["bash", str(hooks_door), "--check", str(tree.path)])
            if not proc.ok(hc):
                raise EngineRefusal(
                    "hooks-seated: the errand worktree has no gates seated — refusing to seat a worker",
                    "run bin/gates/hooks-seated.sh --seat " + str(tree.path),
                )
    # Plan 339.4: the road that made a worktree records it (owner + errand) so the reaper
    # (bin/forge/worktree-reap.py) removes it when the errand closes. One ledger, one writer —
    # the engine asks the same door the shell roads ask. Best effort: never a refusal.
    reaper = roots.root / "bin" / "forge" / "worktree-reap.py"
    if tree.created and reaper.is_file():
        runner(
            [
                "python3", str(reaper), "record", "--path", str(tree.path), "--repo", str(project),
                "--errand", seat_id,
                "--road", environ.get("YMIR_WORKTREE_ROAD") or "engine",
                "--owner", environ.get("YMIR_WORKTREE_OWNER") or errand.role,
            ]
        )

    if not selection.is_verified and not selection.is_raw:
        raise EngineRefusal(
            f"harness '{selection.name}' is not verified for direct launch; verified: {', '.join(harness.VERIFIED)}",
            "pass a raw launch command via --harness, or use a verified harness",
        )

    try:
        chosen = backend_mod.choose(
            requested=errand.backend, env=environ, config_dir=config, runner=runner, probe=probe
        )
    except (ValueError, RuntimeError) as exc:
        raise EngineRefusal(str(exc), "start a herdr server or install tmux") from exc

    if errand.kind not in KINDS:
        raise EngineRefusal(f"unsupported kind '{errand.kind}' (supported: {', '.join(KINDS)})", "")
    if errand.kind == "ship" and errand.mode not in MODES:
        raise EngineRefusal(f"unsupported mode '{errand.mode}' (supported: {', '.join(MODES)})", "")

    worth, worth_why = errand.worth_a_smith, errand.worth_why
    if worth == "unknown":
        worth, worth_why = _worth_a_smith(roots, brief_text, runner)
        if worth == "no" and not errand.force:
            raise EngineRefusal(
                f"this errand is not worth a smith ({worth_why})",
                "answer it in hand, or pass --force to override and record the override",
            )

    # WHO SENT IT, recorded before the worker can finish: the reply record `bin/agents/reply.sh` reads and the
    # errand's own `<id>.sender`. A record that cannot be written is kept in the meta, never a refusal.
    sender = _sender_for(errand, brief_text or errand.request, runner=runner)
    sender_argv = ["bash", str(_sender_door()), "record", seat_id, "--sender", sender, "--shelf", str(state)]
    sender_kept = proc.ok(runner(sender_argv))
    prompt_path, prompt_body = _prompt_for(
        roots, errand, seat_id, brief_text or errand.request, sender=sender, runner=runner
    )
    # The generator is told WHERE THE PINS LIVE, and that is the project tree, never
    # the worktree: the spawn deletes the worktree's `.pi/extensions` so pi does not
    # load one tool twice (the one-home change), and a door that removed what it then
    # demanded refused every pi dispatch — "holds no .pi/extensions tree" (measured
    # 2026-11-09). `cd` still goes to the worktree: the launch script does that, and
    # this argument only decides which extension set is named (RULES/13).
    # A WORKTREE IS NOT A ROOT (2026-11-10). The generator is told where the pins
    # live, and a seat whose BROKK_HOME is a Yggdrasil worktree — the ordinary shape
    # for an errand that spawns another — has no `.pi/extensions` of its own by
    # design (the sparse-checkout exclusion), so naming it refused every seat with
    # "holds no .pi/extensions tree". The pins live in the MAIN tree; git answers
    # which one that is from a linked worktree in one command.
    pins_root = roots.root
    if not (pins_root / ".pi" / "extensions").is_dir():
        common = runner(
            ["git", "-C", str(roots.root), "rev-parse", "--path-format=absolute", "--git-common-dir"]
        )
        if proc.ok(common) and (common.stdout or "").strip():
            candidate = Path((common.stdout or "").strip()).parent
            if (candidate / ".pi" / "extensions").is_dir():
                pins_root = candidate
    if selection.name == "claude":
        # The trust dialog waits for a hand nobody lends (2026-11-20): mark the worktree first.
        try:
            from . import claude_seat

            claude_seat.trust(tree.path, environ)
        except (ImportError, OSError, ValueError, TimeoutError):
            pass
    factory_fields: dict[str, str] = {}
    delivery = _delivery_mode(errand.kind, errand.mode, errand.delivery, brief_text, roots, runner)
    if errand.factory:
        launch_cmd, factory_fields = factory_mod.prepare(
            roots, seat_id=seat_id, worktree=tree.path, brief=brief_text, model=selection.model,
            chain=errand.factory, env=environ,
        )
    else:
        launch_cmd = harness.build_launch_command(
            selection, str(prompt_path), launch_cwd=pins_root, runner=runner, seat_cwd=tree.path, errand_id=seat_id,
            role=errand.role,
        )
    script = _launch_script(
        roots, seat_id, tree.path, launch_cmd, lock=errand.lock, delivery=delivery,
        smith_bin=str(roots.root / "bin" / "forge" / "smith-bin"),
    )
    pane_cmd = f"bash {proc.shell_quote(str(script))}"

    seat_state_dir = Path(
        environ.get("XDG_STATE_HOME", str(Path.home() / ".local" / "state"))
    ) / "ymir" / "seats" / seat_id
    seat_state_dir.mkdir(parents=True, exist_ok=True)

    def place() -> backend_mod.Seat:
        try:
            return backend_mod.launch(
                chosen,
                seat_id=seat_id,
                pane_cmd=pane_cmd,
                cwd=tree.path,
                seat_state_dir=seat_state_dir,
                env=environ,
                runner=runner,
                probe=probe,
            )
        except (RuntimeError, ValueError) as exc:
            raise EngineRefusal(str(exc), "check the backend and the worktree, then retry") from exc

    placed = place()

    # --- PROVE THE SEAT: a spawn is not a seat until the agent list shows it ----
    # Measured 2026-11-05: this road printed `spawned … target=wQ:p1` for an errand
    # whose pane held a bare shell while the agent stood in another pane entirely,
    # and three errands died that way while their records claimed a worker. The
    # proof is ONE door (bin/seat/seat-prove.sh), shared with the shell road, so
    # neither road can claim a seat it never saw.
    relaunched = ""
    if errand.factory:
        # no coding agent stands in a factory pane: the runner itself is the proof
        up = factory_mod.wait_started(state, seat_id, seconds=float(environ.get("YMIR_SEAT_SETTLE") or 60))
        seat_pane, seat_state, seat_note = (
            (placed.target, "factory-running", "") if up else ("", "the factory runner never started", "")
        )
    else:
        seat_pane, seat_state, seat_note = _prove_seat(
            roots, placed, tree.path, runner=runner, env=environ
        )
        # A LAUNCH THAT PRODUCED NO AGENT IS TRIED ONCE MORE (2026-12-10). The empty pane is closed
        # first, so two launches can never leave two workers in one worktree.
        if not seat_pane:
            stale_claim = reseat_mod.claim_path(state, seat_id)
            stale_claim.unlink(missing_ok=True)  # a claim left by an earlier errand of this name
            reseat_mod.claim(state, seat_id, f"the launch into {placed.target} produced no agent")
            backend_mod.kill(placed, env=environ, runner=runner, probe=probe)
            relaunched = placed.target
            placed = place()
            seat_pane, seat_state, seat_note = _prove_seat(roots, placed, tree.path, runner=runner, env=environ)

    moment = heartbeat.iso(now)
    heartbeat.baseline(state, seat_id, moment)

    epoch = int(now if now is not None else time.time())
    spawn_gen = f"s{epoch}.{os.getpid()}.{random.randint(0, 32767)}"
    record: dict[str, str] = {
        "id": seat_id,
        "engine": ENGINE_ID,
        "kind": errand.kind,
    }
    if errand.kind == "ship":
        record["mode"] = errand.mode
        record["yolo"] = errand.yolo
    record["delivery"] = delivery
    record.update(
        {
            "harness": selection.name,
            "raw_launch": selection.raw_launch,
            "harness_provenance": selection.provenance,
            "model": selection.model,
            "model_provenance": selection.model_provenance,
            "model_local": "yes" if selection.is_local else "no",
            "effort": selection.effort,
            "backend": placed.backend,
            "backend_reason": chosen.reason,
            "window": seat_pane or placed.target,
            "seat_workspace": placed.workspace,
            "seat": "yes" if seat_pane else "no",
            "seat_state": seat_state,
            "worktree": str(tree.path),
            "worktree_created": "yes" if tree.created else "no",
            "worktree_base": tree.base,
            "worktree_head": tree.head,
            "project": str(project),
            "brief": str(brief_path) if brief_path.is_file() else "",
            "prompt": str(prompt_path),
            "isolation": plan.effective,
            "isolation_declared": plan.declared,
            "isolation_reason": plan.reason,
            "worth_a_smith": worth,
            "worth_why": worth_why,
            "force": "1" if errand.force else "0",
            "locked": "yes" if errand.lock else "no",
            "launched": str(epoch),
            "launch_iso": moment,
            "launch": str(script),
            "spawn_gen": spawn_gen,
            "role": errand.role,
            "road": "pane",
            **factory_fields,
            "sender": sender,
            "sender_recorded": "yes" if sender_kept else "no",
        }
    )
    # H1 — the helm this seat answers to, recorded beside everything else. An errand
    # born under the loud override carries `helm_bypass=` so an orphan can be found.
    for key, value in helm.items():
        record.setdefault(key, value)
    if seat_note:
        record["seat_note"] = seat_note
    if relaunched:
        record["reseated_from"] = relaunched
    for key, value in (errand.extra or {}).items():
        record.setdefault(key, str(value))
    heartbeat.write_meta(state, seat_id, record)
    # the door adds the road, address and machine of the answer to the same record
    runner(sender_argv + ["--meta", str(heartbeat.meta_path(state, seat_id))])
    # one lifecycle record per errand (plan 438): seated is written through the one writer
    lifecycle_mod.record(state, seat_id, "seated", f"pane={seat_pane} worktree={tree.path}",
                         runner=runner, env=environ)

    data_dir = data / seat_id
    data_dir.mkdir(parents=True, exist_ok=True)
    if prompt_body and not brief_path.exists():
        (data_dir / "brief.md").write_text(prompt_body, encoding="utf-8")

    # An UNPROVEN seat is a failure, recorded and reported — the record already says
    # `seat=no` with the evidence, and the status line says `failed:` so the
    # heartbeat, the sweep and the operator all read the same fact.
    if not seat_pane:
        # A CAPPED MODEL LANE HOLDS THE ERRAND, NOT KILLS IT (plan 437): read the pane's
        # own refusal through the one door, record the lane's reset time, queue the errand
        # for state/held/<id>, then hand it back so the shell road holds it in its own shape.
        lane = "claude" if selection.name == "claude" else (
            selection.model.split("/", 1)[0] if "/" in selection.model else selection.name
        )
        hold_door = roots.root / "bin" / "agents" / "lane-hold.sh"
        catalog_door = roots.root / "bin" / "model" / "catalog.sh"
        probed = False
        try:
            probed = hold_door.is_file() and proc.ok(
                runner(["bash", str(hold_door), "probe", lane, placed.target, placed.backend])
            )
        except Exception:  # noqa: BLE001 - the failure below still stands
            probed = False
        if probed:
            import json as _json
            until, detail = "-", "capped"
            try:
                lines = (runner([str(catalog_door), "--lane-state", lane]).stdout or "").splitlines()
                if len(lines) > 1:
                    cells = _json.loads("[" + lines[1].strip() + "]")
                    until = str(cells[2] or "-")
                    detail = str(cells[3] or "capped")
            except Exception:  # noqa: BLE001
                pass
            replay = [str(roots.root / "bin" / "agents" / "einherjar-spawn.sh"), seat_id, "--relaunch"]
            try:
                runner(["bash", str(hold_door), "hold", seat_id, lane, until, f"capped · {detail}",
                        "--kind", "spawn", "--cwd", str(project), "--", *replay])
            except Exception:  # noqa: BLE001
                pass
            heartbeat.append(
                state, seat_id,
                f"held: lane {lane} capped until {until} — the errand waits in state/held/{seat_id} ({detail})",
            )
            raise EngineRefusal(
                f"lane {lane} is capped until {until} — errand held at state/held/{seat_id}",
                "bin/agents/lane-hold.sh release (Nornir starts it when the lane opens)",
            )
        heartbeat.append(
            state,
            seat_id,
            f"failed: the launch produced NO agent, twice — pane {placed.target} holds no agent and none "
            f"stands in {tree.path} ({seat_state})",
        )
        # THE ARM MUST HEAR IT (the Allfather, 2026-11-10). A desktop note is not a wake:
        # the helm-holding session drains state/.wake-queue, and this road used to notify
        # nothing at all, so a seat that never proved left the session believing a worker
        # was running. ONE helper, shared with the shell spawner (bin/seat/seat-wake.sh).
        _seat_wake(roots, seat_id, "failed", placed.target, tree.path, seat_state, environ, runner)
        raise EngineError(
            f"seat '{seat_id}' was launched into {placed.target} but NO agent stands there or in "
            f"{tree.path} — the errand is not running ({seat_state})"
        )

    if relaunched:
        reseat_mod.tell_helm(
            state,
            f"seat {seat_id}: the launch into {relaunched} produced no agent; RE-SEATED once in {seat_pane}",
            runner=runner,
        )
    else:
        reseat_mod.claim_path(state, seat_id).unlink(missing_ok=True)  # a new errand has its one re-seat

    watcher = roots.root / "bin" / "eindri-watch.sh"
    if watcher.is_file():
        runner([
            str(watcher), "arm-silence", seat_id,
            "--window", environ.get("EINDRI_SILENT_WINDOW", "1800"),
        ])

    return seat_id


def _asking_runner(roots, errand: Errand, environ: Mapping[str, str], runner: proc.Runner) -> proc.Runner:
    """The runner that answers "can pi serve this model?" for a factory errand.

    The online lane's key lives in the vault, and `pi --list-models` only names the provider's models when it
    holds it. Only these questions see the key (the factory runner reads it again for itself), so it never
    reaches the seat record or the launch script.
    """
    keyed = factory_mod.lane_env(errand.model, root=roots.root, env=environ, runner=runner)

    def run(argv, **kwargs):
        if kwargs.get("env") is None:
            kwargs["env"] = keyed
        return runner(argv, **kwargs)

    return run


def _factory_errand(roots, errand: Errand, seat_id: str, project: Path, brief_text: str,
                    environ: Mapping[str, str], runner: proc.Runner,
                    probe=proc.which) -> Errand:
    """Make an errand ready for the factory road, or fail it before anything is created.

    An `EngineError`, never the strangler's hinge: on a refusal the shell door
    would seat a free-form pane, which is not what was asked for.
    """
    if errand.factory not in factory_mod.CHAINS:
        raise EngineError(f"unknown factory '{errand.factory}' (known: {', '.join(factory_mod.CHAINS)})")
    if errand.harness not in ("", "pi"):
        raise EngineError(f"the smithy runs pi only — a factory errand cannot run on '{errand.harness}'")
    # A run that cannot start is refused HERE, before the worktree and the pane are made: the chains are uv
    # scripts and their worker is pi, so a seat without either would seat a run whose runner dies at once. The
    # words are `factory.choose`'s own, so a forced road and a chosen one refuse in one voice.
    for tool in ("uv", "pi"):
        if not probe(tool):
            raise EngineError(f"{tool} is not on PATH, so the smithy cannot run here")
    if not factory_mod.stamped(project, seat_id, errand.factory, env=environ, runner=runner):
        raise EngineError(f"{project} has no stamped smithy (smidja/) — stamp it with the smithy's scripts/install.py")
    try:
        model, _ = factory_mod.pick_model(errand.model, root=roots.root, env=environ, runner=runner)
    except ValueError as exc:
        raise EngineError(str(exc)) from exc
    return replace(errand, harness="pi", model=model,
                   mode="direct-PR" if factory_mod.wants_pr(brief_text) else "local-only")


def errand_from(errand: Errand) -> dict[str, str]:  # pragma: no cover - convenience
    return {k: str(v) for k, v in asdict(errand).items()}
