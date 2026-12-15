"""claude_seat — what a Claude Code worker needs to start with no human click.

Measured 2026-11-20 on the dev machine: Claude workers sat on three kinds of screen
that nobody was watching.

* The model: `claude --model claude/claude-opus-5-5` answers "There's an issue with
  the selected model" and waits. Claude takes a bare id or an alias, never a
  provider/model token. The bare name comes from the allow-list (allow.py), so the
  seat and the policy name the model the same way.
* The trust dialog: Claude asks "Yes, I trust this folder" in any folder whose
  entry in `~/.claude.json` lacks `hasTrustDialogAccepted`. A worktree under a
  project that was never opened by hand is such a folder. `trust()` marks one seat
  folder, under a lock, with an atomic replace that keeps every other key. It
  never marks `$HOME` or `/`: trusting the home trusts every folder below it.
* Permission dialogs: a tool outside the profile's allow list stops the worker at
  a dialog. The seat runs in `dontAsk` mode (an unlisted tool is denied and the
  worker carries on), with the shipped profile's allow and deny lists, plus one
  allow entry per MCP server Claude is configured with. Hooks are untouched.

`classify()` reads a pane and names what the worker is stuck on, so the seat check
in bin/seat/herdr-run.sh can call a stuck seat FAILED with its reason.

The profile is chosen by ROLE (RULES/08, appended 2026-11-21): `profile_for()` gives the
judge (role forseti) `claude-judge.settings.json`, which opens exactly one merge road (the
door, bin/forge/judge-merge.sh / bin/agents/pr-seal.sh seal) and still denies raw
`gh pr merge`; every other role gets `claude-worker.settings.json`, which refuses both.
Measured that night: three judges approved and were refused at the merge, because every
Claude seat carried the worker profile.

CLI (bin/seat/claude-seat.sh is its door):
  claude_seat.py trust <dir>
  claude_seat.py profile <ymir-tree> [role]     -> the profile path for that role
  claude_seat.py settings <profile.json> <seat-cwd> <out.json>
  claude_seat.py verify <settings.json>
  classify < pane-text            -> prints `<state>\t<reason>`
"""

from __future__ import annotations

import contextlib
import fcntl
import json
import os
import re
import shlex
import sys
import tempfile
import time
from pathlib import Path
from typing import Iterator, Mapping

EXIT_OK, EXIT_FAULT, EXIT_USAGE, EXIT_REFUSED = 0, 1, 2, 3


# ── trust ────────────────────────────────────────────────────────────────────────


def config_path(env: Mapping[str, str] | None = None) -> Path:
    environ = env if env is not None else os.environ
    explicit = environ.get("CLAUDE_CONFIG_FILE", "")
    if explicit:
        return Path(explicit)
    return Path(environ.get("HOME", str(Path.home()))) / ".claude.json"


@contextlib.contextmanager
def _locked(target: Path, timeout: float = 10.0) -> Iterator[None]:
    """One writer at a time among the house's own writers of ~/.claude.json."""
    lock = target.with_name(target.name + ".ymir-lock")
    fd = os.open(str(lock), os.O_CREAT | os.O_RDWR, 0o600)
    try:
        deadline = time.monotonic() + timeout
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() > deadline:
                    raise TimeoutError(f"could not lock {lock} within {timeout:.0f}s")
                time.sleep(0.1)
        yield
    finally:
        os.close(fd)


def _write_atomic(target: Path, data: dict) -> None:
    fd, tmp = tempfile.mkstemp(prefix=target.name + ".ymir.", dir=str(target.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp, 0o600)
        os.replace(tmp, target)
    except BaseException:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(tmp)
        raise


def _is_trusted(data: dict, key: str) -> bool:
    entry = (data.get("projects") or {}).get(key)
    return isinstance(entry, dict) and entry.get("hasTrustDialogAccepted") is True


def trust(folder: str | Path, env: Mapping[str, str] | None = None) -> str:
    """Mark one seat folder trusted. Returns 'already', 'marked'; raises ValueError on refusal."""
    environ = env if env is not None else os.environ
    path = Path(folder).expanduser()
    if not path.is_absolute():
        raise ValueError(f"'{folder}' is not an absolute path")
    path = Path(os.path.realpath(path))
    home = Path(os.path.realpath(environ.get("HOME", str(Path.home()))))
    if path == home or path == Path("/") or home.is_relative_to(path):
        raise ValueError(
            f"refusing to trust {path}: it is the home or above it, and trusting it would trust every folder below"
        )
    if not path.is_dir():
        raise ValueError(f"{path} is not a folder")
    target = config_path(environ)
    key = str(path)
    with _locked(target):
        # Claude rewrites this file from its own memory; a write it makes between our
        # read and our replace can drop our key. So verify, and apply once more.
        for _attempt in range(3):
            data = json.loads(target.read_text(encoding="utf-8")) if target.exists() else {}
            if not isinstance(data, dict):
                raise ValueError(f"{target} is not a JSON object — not touched")
            if _is_trusted(data, key):
                return "already" if _attempt == 0 else "marked"
            projects = data.setdefault("projects", {})
            entry = projects.setdefault(key, {})
            entry.setdefault("allowedTools", [])
            entry["hasTrustDialogAccepted"] = True
            _write_atomic(target, data)
            time.sleep(0.05)
        reread = json.loads(target.read_text(encoding="utf-8"))
        if _is_trusted(reread, key):
            return "marked"
    raise ValueError(f"{key} was marked three times and lost each time — a Claude process keeps rewriting {target}")


# ── settings ─────────────────────────────────────────────────────────────────────

_SERVER_NAME = re.compile(r"[^A-Za-z0-9_-]")


def mcp_servers(seat_cwd: str | Path, env: Mapping[str, str] | None = None) -> list[str]:
    """The MCP server names Claude will load in this folder: user scope, project scope, .mcp.json."""
    names: set[str] = set()
    target = config_path(env)
    try:
        data = json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        data = {}
    names.update((data.get("mcpServers") or {}).keys())
    cwd = Path(os.path.realpath(seat_cwd))
    for key, entry in (data.get("projects") or {}).items():
        if isinstance(entry, dict) and (cwd == Path(key) or cwd.is_relative_to(Path(key))):
            names.update((entry.get("mcpServers") or {}).keys())
    for parent in (cwd, *cwd.parents):
        mcp_json = parent / ".mcp.json"
        if mcp_json.is_file():
            with contextlib.suppress(OSError, ValueError):
                names.update((json.loads(mcp_json.read_text(encoding="utf-8")).get("mcpServers") or {}).keys())
            break
    return sorted(_SERVER_NAME.sub("_", n) for n in names if n)


# ── the profile, by role ─────────────────────────────────────────────────────────

HARNESS_DIR = Path(".agents") / "harnesses"
WORKER_PROFILE = HARNESS_DIR / "claude-worker.settings.json"
JUDGE_PROFILE = HARNESS_DIR / "claude-judge.settings.json"
MODE_FILE = HARNESS_DIR / "claude-seat.mode"


def permission_mode(tree: str | Path | None = None) -> str:
    """The ONE launch mode for every Claude seat (plan 439): read from .agents/harnesses/claude-seat.mode.

    Both the launch roads and the liveness detector read this file, so the seat and the check that judges it
    cannot disagree. A missing or empty file keeps the documented default, dontAsk.
    """
    base = Path(tree) if tree else Path(__file__).resolve().parents[2]
    try:
        value = (base / MODE_FILE).read_text(encoding="utf-8").splitlines()[0].strip()
    except (OSError, IndexError):
        value = ""
    return value or "dontAsk"
# The roles that may merge through the door. One today: the judge. A role is added here only
# by a rule that names it (RULES/08); the name is the figure's, never a person's or a machine's.
JUDGE_ROLES = frozenset({"forseti"})


def role_of(role: str | None, env: Mapping[str, str] | None = None) -> str:
    """The seat's role, lower-cased; '' when none.

    ONLY the role a caller names explicitly. Never an environment variable: an environment is
    inherited, and a spawn run inside the judge's seat must not seat its child as the judge.
    `env` is accepted for call-shape stability and ignored.
    """
    return (role or "").strip().lower()


def profile_for(tree: str | Path, role: str | None = None, env: Mapping[str, str] | None = None) -> Path:
    """The permission profile for a role, from the Ymir tree; refuse when it is absent.

    The judge gets the judge profile; every other role (and no role) the worker profile.
    A judge whose profile is missing is REFUSED, never quietly given the worker's: a judge
    seated without its door approves and then cannot merge, which is the fault this fixes.
    """
    name = role_of(role, env)
    rel = JUDGE_PROFILE if name in JUDGE_ROLES else WORKER_PROFILE
    path = Path(tree) / rel
    if not path.is_file():
        raise ValueError(f"the Claude permission profile for role '{name or 'worker'}' is missing at {path}")
    return path


def settings(profile: str | Path, seat_cwd: str | Path, env: Mapping[str, str] | None = None) -> dict:
    """The shipped worker profile, plus an allow entry for each configured MCP server."""
    base = json.loads(Path(profile).read_text(encoding="utf-8"))
    perms = base.setdefault("permissions", {})
    allow = list(perms.get("allow") or [])
    for name in mcp_servers(seat_cwd, env):
        rule = f"mcp__{name}"
        if rule not in allow:
            allow.append(rule)
    perms["allow"] = allow
    perms["defaultMode"] = permission_mode()
    # RULES/53 (plan 441, P-0181): no Claude seat adds an AI co-author trailer or a "Generated with" PR footer.
    base["includeCoAuthoredBy"] = False
    base["attribution"] = {"commit": "", "pr": ""}
    _point_the_push_guard(base)
    return base


def verify_settings(path: str | Path) -> list[str]:
    """Reasons a seat's settings file would drop permissions or allow AI attribution (plan 441, P-0165/P-0181)."""
    bad: list[str] = []
    try:
        doc = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return [f"settings file cannot be read: {exc}"]
    if not isinstance(doc, dict):
        return ["settings file is not a JSON object"]
    if doc.get("includeCoAuthoredBy") is not False:
        bad.append("includeCoAuthoredBy is not false")
    attr = doc.get("attribution")
    if not isinstance(attr, dict) or attr.get("commit", None) != "" or attr.get("pr", None) != "":
        bad.append("attribution is not off (commit/pr must be empty)")
    perms = doc.get("permissions")
    if not isinstance(perms, dict):
        bad.append("permissions block is missing")
        return bad
    if perms.get("defaultMode") != "dontAsk":
        bad.append(f"defaultMode is {perms.get('defaultMode')!r}, not 'dontAsk'")
    allow = perms.get("allow") or []
    if not any(rule == "Bash" or (isinstance(rule, str) and rule.startswith("Bash(")) for rule in allow):
        bad.append("Bash is not allowed, so a worker's commit is refused at the permission prompt")
    deny = perms.get("deny") or []
    if not any(isinstance(r, str) and "pr merge" in r for r in deny):
        bad.append("raw gh pr merge is not denied")
    return bad


def _point_the_push_guard(profile: dict) -> None:
    """Point the profile's push guard at the tree that writes this seat's settings.

    The shipped hook looks for the guard in the installed runtime; a seat written from a newer
    tree uses that tree's guard. A guard that is gone (a reaped worktree) allows, never blocks:
    the profile's deny rules still stand.
    """
    guard = shlex.quote(str(Path(__file__).resolve().with_name("push_guard.py")))
    for entry in (profile.get("hooks") or {}).get("PreToolUse") or []:
        for hook in entry.get("hooks") or []:
            if "push_guard.py" in hook.get("command", ""):
                hook["command"] = f"[ -f {guard} ] || exit 0; exec python3 {guard} hook"


# ── classify a pane ──────────────────────────────────────────────────────────────

# A dialog is a fault only when it is ON SCREEN NOW: its words and a numbered option
# line ("❯ 1. Yes …") both sit in the last lines of the pane. A reply is a fault only
# when Claude printed it (a line led by its reply or result marker), never when the
# words are part of the brief echoed above — a brief about these faults quotes them.
_DIALOGS: tuple[tuple[str, str, re.Pattern[str]], ...] = (
    ("trust", "the trust dialog is open", re.compile(
        r"trust this folder|Do you trust the files|Yes, I trust|Is this a project you trust", re.I)),
    ("confirm", "a model-switch confirmation is open", re.compile(
        r"Yes, switch to|switch to (Opus|Sonnet|Haiku|Fable)\?|Switch model\?", re.I)),
    ("permission", "a permission dialog is open", re.compile(
        r"Do you want to (proceed|make this edit|create|allow|run)|Allow this (tool|command)|"
        r"don't ask again for", re.I)),
)
_OPTION = re.compile(r"^\s*(❯|>)?\s*\d\.\s+\S")
_REPLIES: tuple[tuple[str, str, re.Pattern[str]], ...] = (
    ("model", "Claude refused the model", re.compile(
        r"issue with the selected model|model .{0,40}(not found|does not exist|not available)|invalid model", re.I)),
    ("login", "Claude is not signed in", re.compile(
        r"Please run /login|Invalid API key|OAuth token has expired|Not logged in", re.I)),
)
_REPLY_LINE = re.compile(r"^\s*(⏺|⎿|✗|●|Error:|API Error)")

# What a Claude pane shows once the worker has done anything: a spinner with its
# interrupt hint, or a tool line.
_WORKING = re.compile(r"esc to interrupt|\b(Bash|Read|Update|Write|Edit|Grep|Glob|Search)\(")


def classify(text: str, state: str = "") -> tuple[str, str]:
    """Name what the pane shows: ('ok', why) or ('<fault>', reason)."""
    lines = [ln for ln in text.splitlines() if ln.strip()]
    bottom = lines[-18:]
    if any(_OPTION.match(ln) for ln in bottom):
        joined = "\n".join(bottom)
        for name, reason, pattern in _DIALOGS:
            if pattern.search(joined):
                return name, reason
    for ln in lines[-40:]:
        if _REPLY_LINE.match(ln):
            for name, reason, pattern in _REPLIES:
                if pattern.search(ln):
                    return name, reason
    if state == "working" or _WORKING.search("\n".join(lines[-40:])):
        return "ok", "the worker is working"
    if state in ("done", "idle") and any(ln.lstrip()[:1] in ("⏺", "●") for ln in lines[-40:]):
        return "ok", f"the worker answered (herdr state '{state}')"
    return "empty", f"no sign of work (herdr state '{state or 'unknown'}') — the brief did not land"


# ── CLI ──────────────────────────────────────────────────────────────────────────


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__.split("CLI (")[1].split("\n", 1)[1].rstrip() if "CLI (" in (__doc__ or "") else "")
        return EXIT_OK if argv else EXIT_USAGE
    cmd, rest = argv[0], argv[1:]
    try:
        if cmd == "trust" and len(rest) == 1:
            print(f"{trust(rest[0])}\t{os.path.realpath(rest[0])}")
            return EXIT_OK
        if cmd == "settings" and len(rest) == 3:
            data = settings(rest[0], rest[1])
            Path(rest[2]).parent.mkdir(parents=True, exist_ok=True)
            Path(rest[2]).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
            print(rest[2])
            return EXIT_OK
        if cmd == "verify" and len(rest) == 1:
            bad = verify_settings(rest[0])
            if bad:
                for reason in bad:
                    print(f"refused: {reason}")
                return EXIT_REFUSED
            print("ok")
            return EXIT_OK
        if cmd == "profile" and 1 <= len(rest) <= 2:
            print(profile_for(rest[0], rest[1] if len(rest) == 2 else None))
            return EXIT_OK
        if cmd == "mode" and len(rest) == 1:
            print(permission_mode(rest[0]))
            return EXIT_OK
        if cmd == "classify":
            state = rest[0] if rest else ""
            name, reason = classify(sys.stdin.read(), state)
            print(f"{name}\t{reason}")
            return EXIT_OK
    except ValueError as exc:
        print(f"refused: {exc}", file=sys.stderr)
        return EXIT_REFUSED
    except (OSError, TimeoutError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return EXIT_FAULT
    print("usage: claude_seat.py trust <dir> | profile <tree> [role] | settings <profile> <seat-cwd> <out> | classify [state] < text",
          file=sys.stderr)
    return EXIT_USAGE


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
