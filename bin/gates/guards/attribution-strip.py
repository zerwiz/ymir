#!/usr/bin/env python3
# card:
#   id: attribution-strip
#   does: strip AI co-author trailers and Generated-with footers from a commit message or PR arguments
#   when: commit-msg hook; gh pr create; AI attribution trailer; Generated with footer
#   run: python3 bin/gates/guards/attribution-strip.py file <message-file>
#   effect: write
#   test: bin/gates/tests/test_hooks_seated.sh
#   reason: RULES/53 attribution rules rested on the model's word, outside Ymir's own commit-msg hook
# end card
"""attribution-strip.py — strip AI attribution trailers and footers from a message or PR args (plan 441).

RULES/53: no Co-Authored-By trailer and no "Generated with" footer naming an agent harness or model.
The commit-msg hook and the smith's gh shim run this so the rule never rests on the model's word.

  attribution-strip.py file <path>              rewrite the file in place when it changes
  attribution-strip.py text <path|->            print the stripped text
  attribution-strip.py argv -- <gh args...>     print NUL-separated rewritten args (body/body-file -> --body)
"""
from __future__ import annotations

# --help is answered before anything runs (bin/gates/help-line.py)
if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):
    print('attribution-strip.py — card: id: attribution-strip does: strip AI co-author trailers and Generated-with footers from a commit message or PR arguments when: com…')
    raise SystemExit(0)
import os
import re
import sys

AI_HINT = re.compile(
    r"claude|anthropic|openai|chatgpt|gpt|gemini|copilot|codex|cursor|grok|llm|(?<!\w)ai(?!\w)|bot(?!\w)",
    re.I,
)
COAUTHOR = re.compile(r"^\s*co-authored-by\s*:", re.I)
GENERATED = re.compile(r"^[\s\W]*generated with\b", re.I)
ROBOT = "\U0001F916"


def _strip_line(line: str) -> bool:
    """True when this whole line is an AI attribution trailer or footer."""
    if COAUTHOR.search(line) and (AI_HINT.search(line) or "noreply@" in line.lower()):
        return True
    if GENERATED.search(line):
        return True
    if ROBOT in line and AI_HINT.search(line):
        return True
    return False


def strip_text(text: str) -> str:
    lines = text.splitlines()
    kept: list[str] = []
    for line in lines:
        if _strip_line(line):
            continue
        kept.append(line)
    # drop the blank tail a removed footer leaves behind
    while kept and not kept[-1].strip():
        kept.pop()
    out = "\n".join(kept)
    if out:
        out += "\n"
    return out


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    cmd = argv[0]
    if cmd in ("file", "text") and len(argv) == 2:
        path = argv[1]
        if path == "-":
            text = sys.stdin.read()
        else:
            text = open(path, encoding="utf-8", errors="replace").read()
        stripped = strip_text(text)
        if cmd == "text":
            sys.stdout.write(stripped)
            return 0
        if stripped != text:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(stripped)
        return 0
    if cmd == "argv":
        args = argv[2:] if argv[1:2] == ["--"] else argv[1:]
        out: list[str] = []
        i = 0
        while i < len(args):
            a = args[i]
            if a in ("--title", "-t") and i + 1 < len(args):
                out += [a, strip_text(args[i + 1]).rstrip("\n")]
                i += 2
                continue
            if a.startswith("--title="):
                out.append("--title=" + strip_text(a[len("--title="):]).rstrip("\n"))
                i += 1
                continue
            if a in ("--body", "-b") and i + 1 < len(args):
                out += ["--body", strip_text(args[i + 1]).rstrip("\n")]
                i += 2
                continue
            if a.startswith("--body="):
                out += ["--body", strip_text(a[len("--body="):]).rstrip("\n")]
                i += 1
                continue
            if a in ("--body-file", "-F") and i + 1 < len(args):
                path = args[i + 1]
                if path != "-" and os.path.isfile(path):
                    out += ["--body", strip_text(open(path, encoding="utf-8", errors="replace").read()).rstrip("\n")]
                    i += 2
                    continue
                out += [a, path]
                i += 2
                continue
            if a.startswith("--body-file="):
                path = a[len("--body-file="):]
                if path != "-" and os.path.isfile(path):
                    out += ["--body", strip_text(open(path, encoding="utf-8", errors="replace").read()).rstrip("\n")]
                    i += 1
                    continue
            out.append(a)
            i += 1
        for item in out:
            sys.stdout.buffer.write(item.encode("utf-8") + b"\0")
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
