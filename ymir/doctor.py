"""`ymir doctor` — is this seat what it claims to be? Probes; changes nothing.

    currency   the source clone, the home and the runtime pin against their origin
    units      every systemd user unit whose ExecStart names a file that is not there (STALE)
    doors      each record door answers an MCP initialize
    a2a        the a2a directory answers with its list
               (both are asked with this seat's door token when they are the heart's)
    arm        a session holds the arm (asked of bin/voice/rodd-arm.sh)
    one-home   pi's extensions load from one home (asked of bin/seat/valknut-load.sh --check)

A check that does not apply to this host is a SKIP with its reason (Rule 25). A check that could
not find out is a FAIL: "unverified" is never reported as healthy.

Every address and path comes from `ymir.resolve`. Timeouts: YMIR_DOCTOR_TIMEOUT (seconds) bounds
each probe; the one-home check loads pi and gets ten times that.
"""
from __future__ import annotations

import json
import re
import shlex
import shutil
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import NamedTuple

from ymir import __version__, proc
from ymir.resolve import Address, Resolver

DEFAULT_TIMEOUT = 20.0
FAILING = ("FAIL", "STALE")


class Result(NamedTuple):
    check: str
    target: str
    status: str  # OK · SKIP · FAIL · STALE
    detail: str


def _timeout(r: Resolver) -> float:
    try:
        return float(r.env.get("YMIR_DOCTOR_TIMEOUT") or DEFAULT_TIMEOUT)
    except ValueError:
        return DEFAULT_TIMEOUT


def _last_line(text: str) -> str:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return lines[-1] if lines else ""


# ── seat currency ────────────────────────────────────────────────────────────
def _git(r: Resolver, tree: Path, *args: str) -> proc.Done:
    env = {**r.env, "GIT_TERMINAL_PROMPT": "0"}
    env.setdefault("GIT_SSH_COMMAND", "ssh -o BatchMode=yes -o ConnectTimeout=8")
    return proc.run(["git", "-C", str(tree), *args], env=env, timeout=_timeout(r))


def _currency(r: Resolver, target: str, tree: Path | None, branch: str) -> Result:
    """Compare HEAD with the branch as origin holds it NOW. `ls-remote` reads; it writes nothing."""
    def row(status: str, detail: str) -> Result:
        return Result("currency", target, status, detail)

    if tree is None:
        return row("SKIP", "none seated on this machine")
    if not (tree / ".git").exists():
        return row("SKIP", f"{tree} is not a git tree")
    remote = _git(r, tree, "ls-remote", "origin", f"refs/heads/{branch}")
    if remote.code != 0 or not remote.out.strip():
        why = _last_line(remote.err) or f"origin has no branch {branch}"
        return row("FAIL", f"{tree}: unverified, origin/{branch} could not be read ({why})")
    tip = remote.out.split()[0]
    head = _git(r, tree, "rev-parse", "HEAD").out.strip()
    if head == tip:
        return row("OK", f"{tree} is at origin/{branch} {tip[:9]}")
    fix = f"git -C {tree} pull --ff-only"
    if _git(r, tree, "cat-file", "-e", f"{tip}^{{commit}}").code != 0:
        return row("FAIL", f"{tree} is behind origin/{branch} {tip[:9]}, which it has not fetched. {fix}")
    behind = _git(r, tree, "rev-list", "--count", f"HEAD..{tip}").out.strip()
    ahead = _git(r, tree, "rev-list", "--count", f"{tip}..HEAD").out.strip()
    if behind == "0":
        return row("OK", f"{tree} holds origin/{branch} {tip[:9]} and is {ahead} commit(s) ahead")
    if ahead == "0":
        return row("FAIL", f"{tree} is {behind} commit(s) behind origin/{branch}. {fix}")
    return row("FAIL", f"{tree} is {behind} commit(s) behind and {ahead} ahead of origin/{branch}. "
                       "A fast-forward cannot settle it; its owner decides.")


def _upstream_branch(r: Resolver, tree: Path) -> str:
    """The branch the tree tracks on origin; `main` when it tracks none."""
    done = _git(r, tree, "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}")
    upstream = done.out.strip() if done.code == 0 else ""
    return upstream.removeprefix("origin/") if upstream.startswith("origin/") else "main"


def check_currency(r: Resolver) -> list[Result]:
    home = r.home()
    return [
        _currency(r, "repo", r.checkout(), "main"),
        _currency(r, "home", home if home.is_dir() else None, _upstream_branch(r, home)),
        _currency(r, "runtime", r.runtime_pin(), r.runtime_branch()),
    ]


# ── systemd user units ───────────────────────────────────────────────────────
INTERPRETERS = re.compile(r"^(ba|da|z)?sh$|^python[\d.]*$|^node$|^bun$|^ruby$|^perl$")


def _unit_lines(path: Path) -> list[str]:
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    return re.sub(r"\\\n\s*", " ", text).splitlines()


def _unit_settings(unit: Path) -> tuple[list[str], str]:
    """(ExecStart lines, WorkingDirectory) after the drop-ins, as systemd merges them."""
    commands: list[str] = []
    workdir = ""
    for path in [unit, *sorted(unit.parent.glob(f"{unit.name}.d/*.conf"))]:
        for line in _unit_lines(path):
            key, sep, value = line.strip().partition("=")
            if not sep:
                continue
            key, value = key.strip(), value.strip()
            if key == "ExecStart":
                commands = [*commands, value] if value else []  # an empty value resets the list
            elif key == "WorkingDirectory":
                workdir = value.lstrip("-")
    return commands, workdir


def _expand(r: Resolver, word: str) -> str | None:
    """%h and `~` expanded. None when the word holds something only systemd can fill in."""
    word = word.replace("%h", str(r.user_home))
    if word == "~" or word.startswith("~/"):
        word = str(r.user_home) + word[1:]
    return None if re.search(r"%[A-Za-z]|\$", word) else word


def _missing_file(r: Resolver, command: str, workdir: str) -> str:
    """The file this ExecStart needs and does not have, or empty. Only the program and, behind an
    interpreter, its script are judged: an argument may name a file the program creates."""
    try:
        words = shlex.split(command.lstrip("-@:+!"))
    except ValueError:
        return ""
    if not words:
        return ""
    program = _expand(r, words.pop(0))
    if program is None:
        return ""
    if program.startswith("/") and not Path(program).exists():
        return program
    name = Path(program).name
    if name == "env":
        while words and (words[0].startswith("-") or "=" in words[0]):
            words.pop(0)
        if not words:
            return ""
        program = _expand(r, words.pop(0)) or ""
        if program.startswith("/") and not Path(program).exists():
            return program
        name = Path(program).name
    if not INTERPRETERS.match(name):
        return ""
    shell = name.endswith("sh")
    while words and words[0].startswith("-"):
        flag = words.pop(0)
        # inline code or a module: there is no script file to look for. A shell bundles its
        # flags, so `-lc` and `-ec` are `-c` too.
        if flag in ("-c", "-m", "-e", "--eval") or (shell and re.fullmatch(r"-[a-z]*c[a-z]*", flag)):
            return ""
    if name == "bun" and words[:1] == ["run"]:
        words.pop(0)
    # only a word that reads as a file is judged: `bun run start` and `--import tsx` name no file
    if not words or not ("/" in words[0] or Path(words[0]).suffix):
        return ""
    script = _expand(r, words[0])
    if script is None:
        return ""
    if not script.startswith("/"):
        base = _expand(r, workdir) if workdir else None
        if not base or not base.startswith("/"):
            return ""
        script = str(Path(base) / script)
    return "" if Path(script).exists() else script


def check_units(r: Resolver) -> list[Result]:
    if not shutil.which("systemctl", path=r.env.get("PATH", "")):
        return [Result("units", "systemd", "SKIP", "no systemctl on this host")]
    unit_dir = r.config_home / "systemd" / "user"
    units = sorted(p for p in unit_dir.glob("*.service") if p.resolve() != Path("/dev/null"))
    if not units:
        return [Result("units", "systemd", "SKIP", f"no user units in {unit_dir}")]
    stale = []
    for unit in units:
        if not unit.exists():
            stale.append(Result("units", unit.name, "STALE", "the unit file is a dangling link"))
            continue
        commands, workdir = _unit_settings(unit)
        for command in commands:
            missing = _missing_file(r, command, workdir)
            if missing:
                stale.append(Result("units", unit.name, "STALE", f"ExecStart names {missing}, which is not there"))
                break
    return stale or [Result("units", "systemd", "OK", f"{len(units)} user units, every ExecStart file present")]


# ── network doors ────────────────────────────────────────────────────────────
# No proxy: these are loopback and tailnet addresses, and a proxy answering for them is a lie.
_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))

INITIALIZE = {
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {},
               "clientInfo": {"name": "ymir-doctor", "version": __version__}},
}


def _door_token(r: Resolver, url: str) -> tuple[str, str]:
    """(this seat's door token, why there is none) for a request to `url`.

    The heart's tailnet doors ask every other seat for its token (plan 194). As in the gateway, it
    is read from the vault by `door-token.sh emit` and sent to the heart's address and nowhere
    else. The heart's own loopback doors ask for none."""
    fleet = r.fleet()
    heart = "" if fleet.is_heart or not fleet.heart else fleet.tailnet(fleet.heart)
    heart = heart.split("://")[-1].split("/")[0].split(":")[0].lower()
    if not heart or urllib.parse.urlsplit(url).hostname != heart:
        return "", ""
    done, script = _ask_door(r, "bin/ward/door-token.sh", "emit", _timeout(r))
    if done is None:
        return "", f"{script} is missing"
    token = done.out.strip()
    if done.code != 0 or not token:
        return "", _last_line(done.err) or f"door-token.sh exited {done.code}"
    return token, ""


def _request(r: Resolver, url: str, **kwargs) -> tuple[urllib.request.Request, str]:
    """(the request, a note for a refusal). An unredirected header never follows a redirect."""
    request = urllib.request.Request(url, **kwargs)
    token, missing = _door_token(r, url)
    if token:
        request.add_unredirected_header("Authorization", f"Bearer {token}")
    return request, f" (sent without a door token: {missing})" if missing else ""


def _initialize(r: Resolver, url: str, timeout: float) -> tuple[bool, bool, str]:
    """(reached, answered as MCP, detail)."""
    request, note = _request(
        r, url, data=json.dumps(INITIALIZE).encode(), method="POST",
        headers={"content-type": "application/json", "accept": "application/json, text/event-stream"},
    )
    try:
        with _OPENER.open(request, timeout=timeout) as response:
            if "text/event-stream" in response.headers.get("content-type", ""):
                # a stream may stay open: stop at the first data line
                body = next((line[5:] for line in response if line.startswith(b"data:")), b"")
            else:
                body = response.read(1 << 20)
    except urllib.error.HTTPError as error:
        return True, False, f"HTTP {error.code}{note}"
    except (OSError, ValueError) as error:
        return False, False, str(getattr(error, "reason", error))
    try:
        answer = json.loads(body)
        if "error" in answer:
            return True, False, f"error: {answer['error'].get('message', answer['error'])}"
        return True, True, str(answer["result"]["serverInfo"]["name"])
    except (ValueError, KeyError, TypeError, AttributeError):
        return True, False, "the answer is not an MCP initialize result"


def _unreached(check: str, door: Address, why: str) -> Result:
    if door.declared_by:
        return Result(check, door.name, "FAIL", f"{door.url} (from {door.declared_by}) did not answer: {why}")
    return Result(check, door.name, "SKIP", f"nothing declares this door and {door.url} is not up")


def check_record_doors(r: Resolver) -> list[Result]:
    results = []
    for door in r.record_doors():
        reached, answered, detail = _initialize(r, door.url, _timeout(r))
        if answered:
            results.append(Result("mcp", door.name, "OK", f"{door.url} answered initialize ({detail})"))
        elif reached:
            results.append(Result("mcp", door.name, "FAIL", f"{door.url}: {detail}"))
        else:
            results.append(_unreached("mcp", door, detail))
    return results


def check_a2a(r: Resolver) -> list[Result]:
    door = r.a2a_directory()
    url = f"{door.url}/agents"
    request, note = _request(r, url)
    try:
        with _OPENER.open(request, timeout=_timeout(r)) as response:
            listed = json.loads(response.read(1 << 22))
    except urllib.error.HTTPError as error:
        return [Result("a2a", door.name, "FAIL", f"{url}: HTTP {error.code}{note}")]
    except ValueError:
        return [Result("a2a", door.name, "FAIL", f"{url}: the answer is not a JSON agent list")]
    except OSError as error:
        return [_unreached("a2a", door, str(getattr(error, "reason", error)))]
    if not isinstance(listed, list):
        return [Result("a2a", door.name, "FAIL", f"{url}: the answer is not a JSON agent list")]
    return [Result("a2a", door.name, "OK", f"{door.url} lists {len(listed)} agent(s)")]


# ── the doors that own their own fact ────────────────────────────────────────
def _ask_door(r: Resolver, relative: str, arg: str, timeout: float) -> tuple[proc.Done | None, Path]:
    tree = r.doors_tree()
    script = tree / relative
    if not script.is_file():
        return None, script
    env = {**r.env, "BROKK_ROOT_OVERRIDE": str(tree)}
    return proc.run(["bash", str(script), arg], env=env, timeout=timeout, cwd=tree), script


def check_arm(r: Resolver) -> list[Result]:
    done, script = _ask_door(r, "bin/voice/rodd-arm.sh", "who", _timeout(r))
    if done is None:
        return [Result("arm", "rodd", "FAIL", f"cannot ask: {script} is missing")]
    if done.code != 0:
        why = _last_line(done.err) or _last_line(done.out) or f"exit {done.code}"
        return [Result("arm", "rodd", "FAIL", f"no arm is held: {why}")]
    # the first data row of the door's table begins with the holder's seat
    holder = re.search(r'^\s+"([^"]*)"', done.out, re.MULTILINE)
    return [Result("arm", "rodd", "OK", f"held by {holder.group(1)}" if holder else "held")]


def check_one_home(r: Resolver) -> list[Result]:
    if not (r.user_home / ".pi" / "agent").is_dir() and not shutil.which("pi", path=r.env.get("PATH", "")):
        return [Result("one-home", "pi", "SKIP", "pi is not installed on this seat")]
    done, script = _ask_door(r, "bin/seat/valknut-load.sh", "--check", _timeout(r) * 10)
    if done is None:
        return [Result("one-home", "pi", "FAIL", f"cannot ask: {script} is missing")]
    if done.code == 0:
        return [Result("one-home", "pi", "OK", f"valknut-load --check passed in {script.parents[2]}")]
    findings = [" ".join(line.split()) for line in done.out.splitlines()
                if "FAIL" in line and "valknut-load --check" not in line]
    why = "; ".join(findings[:3]) or _last_line(done.err) or f"exit {done.code}"
    return [Result("one-home", "pi", "FAIL", f"{why}. Run: bash {script} --check")]


CHECKS = (check_currency, check_units, check_record_doors, check_a2a, check_arm, check_one_home)


def run(r: Resolver) -> list[Result]:
    """Every check. One that crashes is its own FAIL row; the others still answer."""
    results: list[Result] = []
    for check in CHECKS:
        try:
            results.extend(check(r))
        except Exception as error:  # the report must be whole: name it and go on
            name = getattr(check, "__name__", "check").removeprefix("check_")
            results.append(Result(name, "-", "FAIL", f"the check could not run: {error}"))
    return results
