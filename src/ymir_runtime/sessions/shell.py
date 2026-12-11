"""Which scripts did a shell command RUN? A name mention (`cat x.sh`, `grep y x.sh`) is not a run."""

from __future__ import annotations

import os
import re
import shlex

SHELLS = {"bash", "sh", "zsh", "dash"}
INTERPRETERS = {"python", "python3", "node", "bun"}
SCRIPT = re.compile(r"\.(sh|py|mjs|cjs|js|ts)$")
PREFIXES = {"sudo", "nohup", "exec", "time", "env", "nice", "then", "do", "else", "if", "elif", "while", "!", "{"}
HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")


def _logical_lines(command: str):
    """Lines of a command with heredoc bodies dropped and quoted newlines kept together."""
    ends: list[str] = []
    pending = ""
    for line in command.replace("\\\n", " ").split("\n"):
        if ends:
            if line.strip() == ends[0]:
                ends.pop(0)
            continue
        pending = f"{pending}\n{line}" if pending else line
        try:
            lexer = shlex.shlex(pending, posix=True, punctuation_chars=True)
            lexer.whitespace_split = True
            tokens = list(lexer)
        except ValueError:
            continue
        ends = [m.group(2) for m in HEREDOC.finditer(pending)]
        pending = ""
        yield tokens


def _segments(tokens: list[str]):
    segment: list[str] = []
    for token in tokens:
        if token and set(token) <= set(";&|()"):
            yield segment
            segment = []
        else:
            segment.append(token)
    yield segment


def _run_by(words: list[str], depth: int) -> list[str]:
    while words:
        head = os.path.basename(words[0])
        if ASSIGNMENT.match(words[0]) or head in PREFIXES:
            words = words[1:]
        elif head == "timeout":
            words = words[1:]
            while words and words[0].startswith("-"):
                words = words[2:] if words[0] in ("-s", "-k") else words[1:]
            words = words[1:]
        else:
            break
    if not words:
        return []
    head, rest = os.path.basename(words[0]), words[1:]
    if head in SHELLS:
        for index, word in enumerate(rest):
            if word.startswith("-") and not word.startswith("--"):
                if "n" in word:  # syntax check only
                    return []
                if "c" in word:
                    inner = rest[index + 1] if index + 1 < len(rest) else ""
                    return executed_scripts(inner, depth + 1)
            elif not word.startswith("-"):
                return [os.path.basename(word)] if SCRIPT.search(word) else []
        return []
    if head in INTERPRETERS:
        for word in rest:
            if word in ("-c", "-e", "-m", "--check"):
                return []
            if not word.startswith("-") and SCRIPT.search(word):
                return [os.path.basename(word)]
        return []
    if head in ("source", ".") and rest:
        return [os.path.basename(rest[0])] if SCRIPT.search(rest[0]) else []
    return [head] if "/" in words[0] and SCRIPT.search(head) else []


def executed_scripts(command: str, depth: int = 0) -> list[str]:
    """The basenames of the scripts this command runs, in order, each once."""
    found: list[str] = []
    if depth > 2:
        return found
    for tokens in _logical_lines(command or ""):
        for segment in _segments(tokens):
            found += [name for name in _run_by(segment, depth) if name not in found]
    return found
