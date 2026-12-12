#!/usr/bin/env python3
"""readme-claims — the user-facing documents must not claim what the tree does not hold.

Checks, in README.md or every page named:
  1. every repo path a page names in backticks resolves. On the feature shelf (docs/features/, the
     catalogue entries included) the reading is strict: also a path followed by arguments, a brace
     list such as `dir/tool.{sh,py}`, a root-relative link target, and systems/, tests/, ymir/
  2. with --npm, every @zerwiz/<name> resolves on npm
  3. with --ports, a named port is reported with what listens on it, for a human to judge

A path resolves when the tree holds it, or ships it as `<path>.example` (the operator's own copy
of a shipped template). A deliberate absence is waived in writing: `<!-- stale-ok: <reason> -->`
on the line, or the path listed in docs/README-claims.waived. `--catalogue` adds every catalogue
entry and feature page to the files checked.

A CHANGE LOG section is a record, not a claim: an entry says what was true the day it was written
(a path before a file moved, a command before a door was renamed), and RULES/06 forbids rewriting
it. So no line inside a `## CHANGE LOG` section — any heading level, case-insensitive — is read
as a current claim. The body above it still is.

  bin/gates/checks/readme-claims.sh [--root DIR] [--catalogue] [--npm] [--ports] [FILE...]

Exit: 0 every claim resolves · 1 a claim does not · 2 usage.
"""
from __future__ import annotations

import os
import re
import subprocess
import sys
from pathlib import Path

VERSION = "1.2.0"
ROOT = Path(os.environ.get("YMIR_CLAIMS_ROOT") or Path(__file__).resolve().parents[3])

PREFIXES = (
    "bin/", "apps/", "src/", "packages/", "tools/", "config/", ".agents/", "scripts/", "docs/",
    "registry/", "RULES/", "midgard/", "deploy/", "packaging/",
)
SHELF_PREFIXES = PREFIXES + ("systems/", "tests/", "ymir/")
SPAN = re.compile(r"`([^`]+)`")
LINK = re.compile(r"\]\(([^)\s]+)\)")
HEADING = re.compile(r"^(#{1,6})\s+(.*)$")
FENCE = re.compile(r"^\s{0,3}(`{3,}|~{3,})")
CHANGE_LOG = re.compile(r"^\s*(?:the\s+)?change\s*log\b", re.IGNORECASE)
PATH = re.compile(r"[A-Za-z0-9_.@/{},-]+")
BRACE = re.compile(r"\{([^{}]*,[^{}]*)\}")
PACKAGE = re.compile(r"@zerwiz/[a-z0-9._-]+")
# a JSON-RPC method, not a file (`tools/list` in an MCP handshake)
NOT_FILES = {"tools/list", "tools/call", "resources/list", "prompts/list"}


def expand(token: str) -> list[str]:
    found = BRACE.search(token)
    if not found:
        return [token]
    head, tail = token[: found.start()], token[found.end():]
    return [path for choice in found.group(1).split(",") for path in expand(head + choice + tail)]


def claims(line: str, strict: bool) -> list[str]:
    spans = SPAN.findall(line)
    if strict:
        words = [word for span in spans for word in span.split()]
        words += [target.split("#")[0] for target in LINK.findall(line)]
    else:
        words = [span for span in spans if "/" in span and "{" not in span and not re.search(r"\s|:", span)]
    prefixes = SHELF_PREFIXES if strict else PREFIXES
    paths: list[str] = []
    for word in words:
        word = re.sub(r"(:\d+(-\d+)?|::\w+)$", "", word.rstrip(".,;:"))
        # a word with any other character in it is a placeholder, a glob or code, not a claim
        if not word.startswith(prefixes) or not PATH.fullmatch(word):
            continue
        for path in expand(word):
            if "{" in path or path in NOT_FILES or re.fullmatch(r"RULES/\d{1,2}", path) or "NN-" in path:
                continue
            paths.append(path)
    return list(dict.fromkeys(paths))


def resolves(path: str) -> bool:
    return (ROOT / path).exists() or (ROOT / f"{path}.example").exists()


def waivers() -> set[str]:
    listed = ROOT / "docs/README-claims.waived"
    if not listed.is_file():
        return set()
    return {line for line in listed.read_text().splitlines() if line and not line.startswith("#")}


def catalogue() -> list[Path]:
    return sorted((ROOT / "docs/features/_catalogue/entries").glob("*.md")) + sorted(
        (ROOT / "docs/features").glob("*.md")
    )


def npm_has(package: str) -> bool:
    try:
        return subprocess.run(["npm", "view", package, "version"], capture_output=True, timeout=25).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def listener(port: str) -> str:
    try:
        out = subprocess.run(["ss", "-Htlnp"], capture_output=True, text=True).stdout
    except OSError:
        return "nothing listening"
    for row in out.splitlines():
        if f":{port} " in row:
            name = re.search(r'users:\(\("([^"]+)', row)
            return name.group(1) if name else row.split()[3]
    return "nothing listening"


def main(argv: list[str]) -> int:
    global ROOT
    npm = ports = whole = False
    files: list[Path] = []
    args = iter(argv)
    for arg in args:
        # --root DIR judges another checkout with this door's rules (the ward's own tree keeps the code)
        if arg == "--root" or arg.startswith("--root="):
            value = arg.partition("=")[2] or next(args, "")
            if not value:
                print("error: --root needs a folder", file=sys.stderr)
                return 2
            ROOT = Path(value).resolve()
        elif arg == "--npm":
            npm = True
        elif arg == "--ports":
            ports = True
        elif arg == "--catalogue":
            whole = True
        elif arg in ("-h", "--help"):
            print(__doc__)
            return 0
        elif arg in ("-v", "--version"):
            print(VERSION)
            return 0
        elif arg.startswith("-"):
            print(f"error: unknown flag {arg}", file=sys.stderr)
            return 2
        else:
            files.append(Path(arg))
    if whole:
        entries = catalogue()
        if not entries:
            print("error: no catalogue found — checking nothing is not a pass", file=sys.stderr)
            return 1
        files += entries
    files = files or [ROOT / "README.md"]

    waived = waivers()
    checked = missing = packages = bad = seen_ports = 0
    print(f"readme-claims[{len(files)}]{{file,line,kind,claim}}")
    for file in files:
        rel = str(file).removeprefix(f"{ROOT}/")
        try:
            text = file.read_text(errors="replace")
        except OSError:
            print(f'  "{rel}","0","MISSING FILE","{rel}"')
            missing += 1
            continue
        strict = file.resolve().is_relative_to((ROOT / "docs/features").resolve())
        # >0 while the reader is inside a CHANGE LOG section: its level, so the next heading of the
        # same or a higher level closes it. An entry records what was true then (RULES/06), so it is
        # never held to the tree as it is now.
        log_level = 0
        # A fenced block's `#` lines are code (a shell comment, a Python one), never headings: a fenced
        # `# changelog` must not open a CHANGE LOG section and silence the rest of the page.
        fence = ""
        for number, line in enumerate(text.splitlines(), 1):
            mark = FENCE.match(line)
            if mark:
                run = mark.group(1)
                if not fence:
                    fence = run
                elif run[0] == fence[0] and len(run) >= len(fence):
                    fence = ""
            heading = None if (fence or mark) else HEADING.match(line)
            if heading:
                level = len(heading.group(1))
                if CHANGE_LOG.match(heading.group(2)):
                    log_level = level
                elif log_level and level <= log_level:
                    log_level = 0
            elif log_level:
                continue
            if "stale-ok:" in line:
                continue
            for path in claims(line, strict):
                checked += 1
                if not resolves(path) and path not in waived:
                    print(f'  "{rel}","{number}","MISSING PATH","{path}"')
                    missing += 1
            for package in sorted(set(PACKAGE.findall(line))):
                packages += 1
                if npm:
                    ok = npm_has(package)
                    bad += not ok
                    print(f'  "{rel}","{number}","PACKAGE {"OK" if ok else "MISSING"}","{package}"')
            # ports, for a human to judge — never an automatic failure
            if ports and "`" in line:
                for port in sorted(set(re.findall(r":(\d{4,5})", line))):
                    seen_ports += 1
                    print(f'  "{rel}","{number}","PORT","{port} → {listener(port)}"')

    print(
        'readme-claims{checked,missing,packages,bad_packages,ports}: '
        f'"{checked}","{missing}","{packages}","{bad}","{seen_ports}"'
    )
    if missing or bad:
        print("help: fix the claim, or waive it in writing — a path that does not resolve is a closed road", file=sys.stderr)
        return 1
    print("readme-claims: every claim resolves")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
