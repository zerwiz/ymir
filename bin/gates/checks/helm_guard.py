#!/usr/bin/env python3
"""helm_guard.py — the helm may not take the wrong road (plan 343).

Reads the rule table beside it (helm-guard.rules.json) and refuses a command, or a file write,
when the session asking is the HELM: the arm lease (or the arm's role sidecar) names the session's
own harness process. A worker has its own harness process, so it is never the helm.

  helm_guard.py --claude                                   a Claude Code PreToolUse payload on stdin
  helm_guard.py --command <text> [--cwd D] [--session-pid N]
  helm_guard.py --write <path>   [--cwd D] [--session-pid N]

Exit 0 allows, 2 refuses (the reason and the door on stderr).

Override: YMIR_GUARD_OVERRIDE=<reason>, in the environment or in front of the one command. It is
printed loudly and written to Runes; when Runes cannot be written the command is refused.

The guard never stops the hall by its own fault: an internal error is reported and allowed.
It is a seatbelt against habit, not a sandbox: a script that runs the road inside itself passes.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(ROOT / "src"))

from ymir_runtime.state import lock  # noqa: E402

TABLE = HERE / "helm-guard.rules.json"
OVERRIDE = "YMIR_GUARD_OVERRIDE"
SHELLS = {"bash", "sh", "zsh", "dash"}
WRAPPERS = {"env", "exec", "nohup", "setsid", "command", "time", "sudo", "nice", "timeout", "stdbuf", "ionice"}
KEYWORDS = {"if", "then", "else", "elif", "do", "while", "until", "!", "{", "}"}
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*\+?=")


# ── who is the helm ─────────────────────────────────────────────────────────


def helm_pids() -> set[str]:
    """The session pids the arm's records name."""
    state = lock.hoard_state_dir()
    lease = Path(os.environ.get("RODD_ARM_LEASE") or state / ".arm.lease")
    try:
        text = lease.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return set()
    try:
        text += " " + (lease.parent / ".arm.role").read_text(encoding="utf-8", errors="replace")
    except OSError:
        pass
    return set(re.findall(r"(?:^|\s)session=([0-9]+)", text)) - {"0", "1"}


def is_helm(session_pid: int | None) -> bool:
    """Walk up from the caller to THIS session's harness process, and no further."""
    named = helm_pids()
    if not named:
        return False
    pid = session_pid or os.getppid()
    for _ in range(lock.ANCESTRY_LIMIT * 2):
        if not pid or pid == 1:
            break
        if str(pid) in named:
            return True
        comm = lock._comm(pid)
        if comm in lock.HARNESS_COMMS or comm == "claude.exe":
            break
        pid = lock._ppid(pid)
    return False


# ── reading a shell command ─────────────────────────────────────────────────


class Command:
    def __init__(self) -> None:
        self.words: list[str] = []
        self.writes: list[str] = []  # redirect targets
        self.heredocs: list[str] = []


def parse(text: str) -> list[Command]:
    """Every simple command in the text, substitutions included. Quoted words stay one word."""
    found: list[Command] = []
    _scan(text, 0, "", found)
    return found


def _scan(text: str, i: int, closer: str, found: list[Command]) -> int:
    cmd = Command()
    word: list[str] | None = None
    redirect = ""
    pending: list[tuple[str, Command]] = []  # heredoc delimiters waiting for the next newline

    def end_word() -> None:
        nonlocal word, redirect
        if word is None:
            return
        value = "".join(word)
        if redirect == ">":
            cmd.writes.append(value)
        elif redirect == "<<":
            pending.append((value, cmd))
        elif not redirect:
            cmd.words.append(value)
        word, redirect = None, ""

    def end_command() -> None:
        nonlocal cmd
        end_word()
        if cmd.words or cmd.writes:
            found.append(cmd)
        cmd = Command()

    def add(piece: str) -> None:
        nonlocal word
        word = (word or []) + [piece]

    n = len(text)
    while i < n:
        c = text[i]
        if c == closer:
            end_command()
            return i + 1
        if c == "\\":
            if i + 1 < n and text[i + 1] != "\n":
                add(text[i + 1])
            i += 2
        elif c == "'":
            j = text.find("'", i + 1)
            j = n if j < 0 else j
            add(text[i + 1 : j])
            i = j + 1
        elif c == '"':
            i += 1
            add("")
            while i < n and text[i] != '"':
                if text[i] == "\\" and i + 1 < n:
                    add(text[i + 1])
                    i += 2
                elif text.startswith("$(", i):
                    i = _scan(text, i + 2, ")", found)
                    add("$()")
                elif text[i] == "`":
                    i = _scan(text, i + 1, "`", found)
                    add("$()")
                else:
                    add(text[i])
                    i += 1
            i += 1
        elif text.startswith("$(", i):
            i = _scan(text, i + 2, ")", found)
            add("$()")
        elif c == "`":
            i = _scan(text, i + 1, "`", found)
            add("$()")
        elif c == "#" and word is None:
            j = text.find("\n", i)
            i = n if j < 0 else j
        elif c in " \t\r":
            end_word()
            i += 1
        elif c == "\n":
            end_command()
            i += 1
            for delimiter, owner in pending:
                body: list[str] = []
                while i < n:
                    j = text.find("\n", i)
                    j = n if j < 0 else j
                    line, i = text[i:j], j + 1
                    if line.strip() == delimiter:
                        break
                    body.append(line)
                owner.heredocs.append("\n".join(body))
            pending = []
        elif text.startswith("<<<", i):
            end_word()
            redirect, i = "<", i + 3
        elif text.startswith("<<", i):
            end_word()
            redirect, i = "<<", i + 2
            if i < n and text[i] == "-":
                i += 1
            while i < n and text[i] in " \t":
                i += 1
        elif c in "<>":
            if word is not None and "".join(word).isdigit():
                word = None  # a file descriptor, as in 2>file
            end_word()
            redirect, i = c, i + 1
            while i < n and text[i] in ">|":
                i += 1
            if i < n and text[i] == "&":  # 2>&1 duplicates a descriptor and writes no file
                redirect, i = "<", i + 1
            while i < n and text[i] in " \t":
                i += 1
        elif c == "&" and text.startswith("&>", i):
            end_word()
            i += 1
        elif c in ";&|()":
            end_command()
            i += 1
        else:
            add(c)
            i += 1
    end_command()
    return n


def unwrap(words: list[str]) -> tuple[list[str], str, str]:
    """(the program and its arguments, a nested script to read, an inline override reason)."""
    words = list(words)
    reason = ""
    while words:
        head = words[0]
        name = os.path.basename(head)
        if ASSIGNMENT.match(head):
            key, _, value = head.partition("=")
            if key == OVERRIDE:
                reason = value.strip()
            words.pop(0)
        elif head in KEYWORDS:
            words.pop(0)
        elif name in WRAPPERS:
            words.pop(0)
            if name == "command" and words[:1] in (["-v"], ["-V"]):
                return [], "", reason
            while words and words[0].startswith("-"):
                flag = words.pop(0)
                if flag in ("-u", "-n", "-k", "-s", "-g") and words:
                    words.pop(0)
            if name == "timeout" and words:
                words.pop(0)  # the duration
        elif name in SHELLS:
            rest = words[1:]
            while rest and rest[0].startswith("-"):
                flag = rest.pop(0)
                if re.fullmatch(r"-[a-z]*c", flag):
                    return [], rest[0] if rest else "", reason
            if not rest:
                return words, "", reason
            words = rest
        elif name == "herdr-run.sh" and words[1:2] == ["run"] and len(words) > 3:
            rest = words[3:]
            words = rest[1:] if rest[0] == "--" else rest
        else:
            words[0] = name
            break
    return words, "", reason


def written_paths(argv: list[str]) -> list[str]:
    """The paths this program would write."""
    if not argv:
        return []
    name, args = argv[0], argv[1:]
    plain = [a for a in args if not a.startswith("-")]
    if name in ("tee", "touch"):
        return plain
    if name in ("cp", "mv", "install", "ln", "rsync") and len(plain) >= 2:
        target = plain[-1]
        # a copy INTO a directory writes <dir>/<source name>
        return [target] + [f"{target.rstrip('/')}/{os.path.basename(s)}" for s in plain[:-1] if _is_dir(target)]
    if name == "sed" and any(a.startswith("-i") or a == "--in-place" for a in args):
        return plain[1:]
    if name == "dd":
        return [a[3:] for a in args if a.startswith("of=")]
    return []


def _is_dir(path: str) -> bool:
    return path.endswith("/") or os.path.isdir(os.path.expanduser(path))


def absolute(path: str, cwd: str) -> str:
    path = re.sub(r"\$\{HOME\}|\$HOME(?![A-Za-z0-9_])", lambda _: str(Path.home()), path)
    for var in ("YMIR_HOME",):
        value = str(lock.ymir_home())
        path = path.replace("${%s}" % var, value).replace("$%s" % var, value)
    path = os.path.expanduser(path)
    return os.path.normpath(os.path.join(cwd, path)) + ("/" if path.endswith("/") else "")


# ── judging ─────────────────────────────────────────────────────────────────


def rules() -> list[dict]:
    return json.loads(TABLE.read_text(encoding="utf-8"))["rules"]


def judge_write(table: list[dict], path: str) -> dict | None:
    bare = path.rstrip("/") or "/"
    for rule in table:
        pattern = rule.get("write")
        if pattern and (re.search(pattern, bare) or re.search(pattern, path)):
            if rule.get("new_only") and os.path.exists(bare):
                continue
            return rule
    return None


def judge(table: list[dict], command: str, cwd: str, depth: int = 0) -> list[tuple[dict, str, str]]:
    """[(rule, what was matched, inline override reason)] for every refused part of the command."""
    hits: list[tuple[dict, str, str]] = []
    for part in parse(command):
        argv, nested, reason = unwrap(part.words)
        if nested and depth < 4:
            hits += [(r, w, o or reason) for r, w, o in judge(table, nested, cwd, depth + 1)]
        if argv[:1] and argv[0] in SHELLS and depth < 4:
            for body in part.heredocs:  # `bash <<EOF` runs its body
                hits += judge(table, body, cwd, depth + 1)
        if argv[:1] == ["cd"] and len(argv) > 1:
            cwd = absolute(argv[1], cwd).rstrip("/") or "/"
        line = " ".join(f'"{a}"' if re.search(r"\s", a) else a for a in argv)
        for rule in table:
            if line and rule.get("command") and re.search(rule["command"], line):
                if not (rule.get("unless") and re.search(rule["unless"], line)):
                    hits.append((rule, line, reason))
        for target in part.writes + written_paths(argv):
            path = absolute(target, cwd)
            rule = judge_write(table, path)
            if rule:
                hits.append((rule, f"write {path}", reason))
    return hits


def record_override(rule_id: str, reason: str) -> bool:
    door = os.environ.get("YMIR_GUARD_RUNES") or str(ROOT / "bin" / "records" / "runes-append.sh")
    message = f"helm guard overridden: rule {rule_id}; reason: {' '.join(reason.split())[:300]}"
    try:
        run = subprocess.run(
            ["bash", door, "helm-guard", "guard.override", "--message", message],
            capture_output=True,
            text=True,
            timeout=20,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    return run.returncode == 0


def verdict(hits: list[tuple[dict, str, str]]) -> tuple[int, list[str]]:
    lines: list[str] = []
    code = 0
    for rule, what, inline in hits:
        reason = inline or os.environ.get(OVERRIDE, "").strip()
        short = what if len(what) <= 120 else what[:117] + "..."
        if reason and record_override(rule["id"], reason):
            lines.append(f"!!! HELM GUARD OVERRIDDEN [{rule['id']}] {short} — reason: {reason} — written to Runes")
            continue
        code = 2
        lines.append(f"helm guard: REFUSED [{rule['id']}] {rule['refuses']}: {short}")
        lines.append(f"  use: {rule['door']}")
        if reason:
            lines.append("  the override could not be written to Runes, so it does not count")
        else:
            lines.append(f'  a true emergency only, logged to Runes: {OVERRIDE}="<why>" <command>')
    return code, lines


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    opts: dict[str, str] = {}
    claude = "--claude" in argv
    rest = [a for a in argv if a != "--claude"]
    for key, value in zip(rest[::2], rest[1::2]):
        opts[key] = value
    command, path, cwd = opts.get("--command", ""), opts.get("--write", ""), opts.get("--cwd", "")
    if claude:
        payload = json.load(sys.stdin)
        tool, data = payload.get("tool_name"), payload.get("tool_input") or {}
        cwd = payload.get("cwd") or cwd
        if tool == "Bash":
            command = data.get("command") or ""
        elif tool in ("Write", "Edit", "MultiEdit"):
            path = data.get("file_path") or ""
    if not (command or path):
        return 0
    session = int(opts["--session-pid"]) if opts.get("--session-pid", "").isdigit() else None
    if not is_helm(session):
        return 0
    cwd = cwd or os.getcwd()
    table = rules()
    hits = judge(table, command, cwd) if command else []
    if path:
        target = absolute(path, cwd)
        rule = judge_write(table, target)
        if rule:
            hits.append((rule, f"write {target}", ""))
    code, lines = verdict(hits)
    if lines:
        print("\n".join(lines), file=sys.stderr)
        if code == 0 and claude:  # Claude hides an allowing hook's stderr; this reaches the screen
            print(json.dumps({"systemMessage": "\n".join(lines)}))
    return code


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as exc:  # a broken seatbelt must not stop the hall
        print(f"helm guard: could not judge ({type(exc).__name__}: {exc}) — allowed", file=sys.stderr)
        sys.exit(0)
