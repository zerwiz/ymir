"""push_guard — judge a worker's push and merge by what the command DOES, not by its text.

The worker's permission profile used to fence these with wildcard rules over the whole
command line, so an honest push-and-PR was refused: `git push -u origin eindri/x; gh pr
create --base main` matched "git push … main", and a PR body that said "merge that first"
matched "gh … pr … merge". Those rules are gone; this guard reads the command into its
simple commands and judges each one's own arguments:

  refused   a push whose destination is main or master · `--all` · `--mirror` ·
            `gh pr merge`, with its flags anywhere ·
            a commit of files nobody named: `git add -A|--all|.|:/`, `git commit -a|--all`
            (plan 459: the profile's prefix rules `Bash(git add -A:*)` and `Bash(git commit -a:*)`
            do not match once an assignment such as `BROKK_STATE_OVERRIDE=… ` stands in front)
  allowed   everything else, the errand's own branch and its pull request included

Text inside a quoted argument or a heredoc body is data. The text of `bash -c` (with or without a
`--`), `eval`, `$(…)` and its old spelling `` `…` `` is a command and is judged too. A word that is
not git, gh, a shell or eval is not the command: the first word after it that is one is judged, so
`sudo -u x …`, `env -i …`, `time -p …`, `nice -n 5 …`, `doas …`, `flock <file> …`, `taskset <mask> …`,
`xargs …`, `watch -n1 …` and `systemd-run --user …` are all read as the push they carry — whatever
the wrapper is called, not a list of the ones we thought of. The profile's other deny rules still apply.

CLI:
  push_guard.py hook               a Claude Code PreToolUse hook (JSON on stdin)
  push_guard.py check <command>    exit 0 allowed · 2 refused, the reason on stderr
"""

from __future__ import annotations

import json
import re
import shlex
import sys

PROTECTED = frozenset({"main", "master"})
_SEPARATORS = set(";&|()")
_HEREDOC = re.compile(r"<<-?[ \t]*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
_ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
_WRAPPERS = frozenset({"env", "nohup", "command", "exec", "sudo", "time", "stdbuf", "setsid",
                       "timeout", "then", "do", "else", "if", "elif", "while", "until", "!", "{"})
# the options of a wrapper that swallow the word after them; any other option is a flag alone
_WRAPPER_VALUE_OPTIONS = {
    "sudo": frozenset({"-C", "-D", "-g", "-h", "-p", "-R", "-r", "-t", "-T", "-U", "-u",
                       "--close-from", "--chdir", "--group", "--host", "--prompt", "--chroot",
                       "--role", "--type", "--command-timeout", "--other-user", "--user"}),
    "env": frozenset({"-u", "-C", "-S", "-P", "-a",
                      "--unset", "--chdir", "--split-string", "--argv0"}),
    "exec": frozenset({"-a"}),
    "time": frozenset({"-f", "-o", "--format", "--output"}),
    "stdbuf": frozenset({"-i", "-o", "-e", "--input", "--output", "--error"}),
    "timeout": frozenset({"-s", "-k", "--signal", "--kill-after"}),
}
_SHELLS = frozenset({"bash", "sh", "zsh", "dash"})
# the programs whose own arguments this guard reads; any other name is a wrapper at most
_PROGRAMS = _SHELLS | frozenset({"git", "gh", "eval"})
_GIT_VALUE_OPTIONS = frozenset({"-C", "-c", "--git-dir", "--work-tree", "--namespace"})
_PUSH_VALUE_OPTIONS = frozenset({"-o", "--push-option", "--receive-pack", "--exec", "--repo"})
_GH_VALUE_OPTIONS = frozenset({"-R", "--repo", "--hostname"})
# `git commit`'s short options that take a value: in a cluster such as `-ma`, what follows is that value
_COMMIT_VALUE_SHORT = frozenset("mFCctS")
_UNNAMED_PATHSPECS = frozenset({".", "./", ":/", ":/.", "*", ":(top)"})
_UNNAMED = "files nobody named — stage named files only (git add <path> …), never -A, . or commit -a"


def _judge_add(args: list[str]) -> str:
    after_dashes = False
    for word in args:
        if word == "--" and not after_dashes:
            after_dashes = True
            continue
        if not after_dashes and word in ("-A", "--all", "--no-ignore-removal"):
            return f"git add {word} would stage {_UNNAMED}"
        if not after_dashes and word.startswith("-") and not word.startswith("--") and "A" in word[1:]:
            return f"git add {word} would stage {_UNNAMED}"
        if (after_dashes or not word.startswith("-")) and word in _UNNAMED_PATHSPECS:
            return f"git add {word} would stage {_UNNAMED}"
    return ""


_COMMIT_VALUE_LONG = frozenset({"--message", "--file", "--author", "--date", "--template", "--reuse-message",
                                "--reedit-message", "--fixup", "--squash", "--trailer", "--cleanup",
                                "--pathspec-from-file"})


def _judge_commit(args: list[str]) -> str:
    skip = False
    for word in args:
        if skip:  # the value of the option before it (`-m "-a note"` is a message, not -a)
            skip = False
            continue
        if word == "--":
            return ""
        if word == "--all":
            return f"git commit --all would commit {_UNNAMED}"
        if word in _COMMIT_VALUE_LONG:
            skip = True
        elif word.startswith("-") and not word.startswith("--"):
            for k, ch in enumerate(word[1:], start=1):
                if ch == "a":
                    return f"git commit {word} would commit {_UNNAMED}"
                if ch in _COMMIT_VALUE_SHORT:
                    skip = k == len(word) - 1  # `-m` or `-am`: the value is the next word
                    break
    return ""


def _strip_heredocs(command: str) -> str:
    """Drop every heredoc body: it is the command's input, not a command."""
    kept: list[str] = []
    waiting: list[str] = []
    for line in command.split("\n"):
        if waiting:
            if line.strip() == waiting[0]:
                waiting.pop(0)
            continue
        kept.append(line)
        waiting = [m.group(2) for m in _HEREDOC.finditer(line)]
    return "\n".join(kept)


def _newlines_to_semicolons(command: str) -> str:
    """An unquoted newline ends a command; a backslash-newline joins it."""
    out: list[str] = []
    quote = ""
    i = 0
    while i < len(command):
        char = command[i]
        if char == "\\" and quote != "'" and i + 1 < len(command):
            if command[i + 1] != "\n":
                out.append(command[i : i + 2])
            i += 2
            continue
        if quote:
            if char == quote:
                quote = ""
        elif char in "'\"":
            quote = char
        elif char == "\n":
            char = " ; "
        out.append(char)
        i += 1
    return "".join(out)


def simple_commands(command: str) -> list[list[str]]:
    """The command split into argument lists. Raises ValueError on unbalanced quotes."""
    lexer = shlex.shlex(_newlines_to_semicolons(_strip_heredocs(command)), posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    commands: list[list[str]] = [[]]
    skip_target = False
    for token in lexer:
        if token and set(token) <= _SEPARATORS | set("<>"):
            if set(token) & set("<>"):
                skip_target = True  # a redirection: the next word is a file, not an argument
            else:
                commands.append([])
                skip_target = False
            continue
        if skip_target:
            skip_target = False
            continue
        commands[-1].append(token)
    return [c for c in commands if c]


def _option_end(argv: list[str], start: int, value_options: frozenset[str]) -> int:
    """The first word from `start` that is neither an option nor an option's value."""
    i = start
    while i < len(argv):
        word = argv[i]
        if word == "--":  # the wrapper's own end of options
            return i + 1
        if not word.startswith("-") or word == "-":
            return i
        i += 2 if word in value_options else 1
    return i


def _unwrap(argv: list[str]) -> list[str]:
    i = 0
    while i < len(argv):
        word = argv[i]
        if _ASSIGNMENT.match(word):
            i += 1
        elif word in _WRAPPERS:
            i = _option_end(argv, i + 1, _WRAPPER_VALUE_OPTIONS.get(word, frozenset()))
            if word == "timeout":
                i += 1  # the duration the command is given
        else:
            break
    return argv[i:]


def _judge_push(args: list[str]) -> str:
    positionals: list[str] = []
    named_remote = False  # `--repo origin` / `--repo=origin` takes the remote's place
    i = 0
    while i < len(args):
        word = args[i]
        if word in ("--all", "--mirror"):
            return f"git push {word} would push main too"
        if word in _PUSH_VALUE_OPTIONS:
            named_remote = named_remote or word == "--repo"
            i += 2
            continue
        if word.startswith("--repo="):
            named_remote = True
            i += 1
            continue
        if not word.startswith("-"):
            positionals.append(word)
        i += 1
    refspecs = positionals if named_remote else positionals[1:]  # else the first is the remote
    for refspec in refspecs:
        # git resolves `refs/heads/main`, and also `heads/main`, to the same branch
        target = refspec.lstrip("+").rsplit(":", 1)[-1].removeprefix("refs/heads/").removeprefix("heads/")
        if target in PROTECTED:
            return f"a push to {target} — a change leaves by pull request from its own branch"
    return ""


def _reads_its_arguments(word: str) -> bool:
    """Whether this word names a program whose arguments are judged (`$GH` for gh included)."""
    return word.rsplit("/", 1)[-1] in _PROGRAMS or word.startswith("$")


def _judge_argv(argv: list[str], depth: int) -> str:
    argv = _unwrap(argv)
    if not argv:
        return ""
    if not _reads_its_arguments(argv[0]):
        # A wrapper carries the command further along: `nice -n 5`, `doas`, `flock <file>`,
        # `taskset <mask>`, `chrt <prio>`, `xargs`, `watch -n1`, `systemd-run --user`. Nothing here
        # lists them; the first word that IS a program this guard reads is the one judged.
        for i in range(1, len(argv)):
            if _reads_its_arguments(argv[i]):
                reason = _judge_program(argv[i:], depth)
                if reason:
                    return reason
        return ""
    return _judge_program(argv, depth)


def _judge_program(argv: list[str], depth: int) -> str:
    """Judge a command whose argv[0] is a program this guard reads."""
    program = argv[0].rsplit("/", 1)[-1]
    rest = argv[1:]
    if program in _SHELLS or program == "eval":
        if program == "eval":
            return judge(" ".join(rest), depth=depth + 1)
        for i, word in enumerate(rest[:-1]):
            if word.startswith("-") and not word.startswith("--") and "c" in word:
                # `bash -c -- 'git push origin main'`: the `--` ends the shell's own options
                j = i + 1
                while j < len(rest) and rest[j] == "--":
                    j += 1
                return judge(rest[j], depth=depth + 1) if j < len(rest) else ""
        return ""
    if program == "git":
        i = 0
        while i < len(rest) and rest[i].startswith("-"):
            i += 2 if rest[i] in _GIT_VALUE_OPTIONS else 1
        if rest[i : i + 1] == ["push"]:
            return _judge_push(rest[i + 1 :])
        if rest[i : i + 1] == ["add"]:
            return _judge_add(rest[i + 1 :])
        if rest[i : i + 1] == ["commit"]:
            return _judge_commit(rest[i + 1 :])
        return ""
    if program == "gh" or program.startswith("$"):
        words: list[str] = []
        i = 0
        while i < len(rest) and len(words) < 2:
            if rest[i] in _GH_VALUE_OPTIONS:
                i += 2
                continue
            if not rest[i].startswith("-"):
                words.append(rest[i])
            i += 1
        if words == ["pr", "merge"]:
            return "gh pr merge — a worker merges only through bin/agents/pr-seal.sh own"
    return ""


def judge(command: str, *, depth: int = 0) -> str:
    """'' when the command may run, else the reason it may not."""
    if depth > 3:
        return ""
    bare = _strip_heredocs(command)
    for inner in re.findall(r"\$\(([^()]*)\)", bare) + re.findall(r"`([^`]*)`", bare):
        reason = judge(inner, depth=depth + 1)
        if reason:
            return reason
    try:
        commands = simple_commands(command)
    except ValueError:
        # unreadable quoting: judge line by line on the words alone, so a broken quote opens nothing
        commands = [part.split() for part in re.split(r"[;&|\n]+", bare)]
    for argv in commands:
        reason = _judge_argv(argv, depth)
        if reason:
            return reason
    return ""


def main(argv: list[str]) -> int:
    if argv[:1] == ["check"] and len(argv) == 2:
        command = argv[1]
    elif argv[:1] == ["hook"]:
        try:
            payload = json.load(sys.stdin)
            command = (payload.get("tool_input") or {}).get("command") or ""
            if payload.get("tool_name") != "Bash":
                return 0
        except (ValueError, AttributeError):
            return 0
    else:
        print("usage: push_guard.py hook | check <command>", file=sys.stderr)
        return 1
    reason = judge(command)
    if reason:
        print(f"refused: {reason}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
