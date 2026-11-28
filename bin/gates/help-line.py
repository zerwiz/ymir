#!/usr/bin/env python3
"""help-line.py — every entry script under bin/ answers --help before it does anything.

Why: a script that does not read --help runs its real work when someone asks it for help.

  bin/gates/help-line.py --check          name every entry script that has no --help (exit 1)
  bin/gates/help-line.py --write [path…]  add the one-line answer to those that lack it
  bin/gates/help-line.py --state <path>   print: own | stamped | forwards | none | exempt | not-entry

The answer is read from the source, never by running the script. `forwards` means the script hands its
arguments to another program (`exec … "$@"`), so --help is that program's to answer.

Not judged: tests, libraries (*-lib / *_lib), gate fragments (checks.d/), the vendored fm-* runtime
and the collaboration kit (both stay byte-comparable to their source), and the paths named with a
reason in bin/gates/registers/help-exempt.tsv.

Exit: 0 every entry script answers · 1 one or more do not · 2 usage.
"""
import ast
import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

MARK = "--help is answered before anything runs (bin/gates/help-line.py)"
EXEMPT_REGISTER = "bin/gates/registers/help-exempt.tsv"
# a place where the script itself reads the flag: a case arm, a comparison, or a list it is tested against
SHELL_READS = re.compile(
    r"""(?:^|[\s|(;])["']?--help["']?(?:\s*\|[^)\n]*)?\)"""          # --help)  --help|help)  -h|--help)
    r"""|-h\s*\|\s*--help|--help\s*\|"""
    r"""|(?:==?|!=|-eq)\s*["']?--help\b|--help["']?\s*\]""", re.M)
PY_READS = re.compile(r"""argparse|["']--help["']""")
JS_READS = re.compile(r"""["']--help["']|parseArgs|commander|yargs""")
FORWARDS = re.compile(r"""^\s*exec\s[^\n]*"\$@"|os\.execv[pe]*\([^\n]*sys\.argv""", re.M)


def tracked(root):
    out = subprocess.run(["git", "ls-files", "-s", "-z", "--", "bin"], cwd=root, capture_output=True, check=True).stdout
    for record in out.split(b"\0"):
        if record:
            meta, name = record.split(b"\t", 1)
            if not meta.startswith(b"120000"):
                yield os.fsdecode(name)


def exemptions(root):
    rows = {}
    register = root / EXEMPT_REGISTER
    if register.exists():
        for line in register.read_text(encoding="utf-8").splitlines():
            if line.strip() and not line.startswith("#"):
                path, _, reason = line.partition("\t")
                rows[path.strip()] = reason.strip()
    return rows


def language(text):
    first = text.split("\n", 1)[0]
    if not first.startswith("#!"):
        return None
    if "python" in first:
        return "py"
    if "node" in first:
        return "js"
    if "bash" in first:
        return "bash"
    if re.search(r"\b(sh|dash)\b", first):
        return "sh"
    return None


def is_judged(rel):
    name = rel.rsplit("/", 1)[-1]
    return not (
        "/tests/" in rel or "/checks.d/" in rel or "/collab/kit/" in rel or name.startswith("fm-")
        or re.search(r"\.test\.|^test_|_test\.py$|(-lib|_lib)\.(sh|py|bash)$", name)
    )


def acts_when_loaded(text):
    """Does loading this python file do something: a loop, or a call that stands on its own?"""
    try:
        body = ast.parse(text).body
    except (SyntaxError, ValueError):
        return False
    for node in body:
        if isinstance(node, (ast.For, ast.While, ast.With)):
            return True
        if isinstance(node, ast.Expr) and isinstance(node.value, ast.Call):
            if not ast.unparse(node.value.func).startswith("sys.path."):
                return True
    return False


def state(rel, text, exempt):
    lang = language(text)
    if lang is None or not is_judged(rel):
        return "not-entry"
    if MARK in text:
        return "stamped"
    code = "\n".join(l for l in text.split("\n") if not l.lstrip().startswith(("#", "//")))
    reads = {"py": PY_READS, "js": JS_READS}.get(lang, SHELL_READS)
    if reads.search(code):
        return "own"
    if lang == "py" and "__main__" not in code and "sys.argv" not in code and not acts_when_loaded(text):
        return "not-entry"  # a module: imported, never run
    if FORWARDS.search(code):
        return "forwards"
    return "exempt" if rel in exempt else "none"


def purpose(rel, text):
    """The header's first sentence, one line; the script's name leads it."""
    name = rel.rsplit("/", 1)[-1]
    words = []
    for line in text.split("\n")[1:40]:
        s = re.sub(r'^(#+|//+|/\*+|\*+|[ru]?""")\s*', "", line.strip()).rstrip('"*/ ').strip()
        if not s or s.startswith(("set ", "from ", "import ", "-*-", "shellcheck", "allow-", "<!--")):
            if words:
                break
            continue
        words.append(s)
        if re.search(r"[.!?]($|\s)", s):
            break
    said = re.sub(r"\s+", " ", " ".join(words))
    m = re.match(r"^(.{10,}?[.!?])(\s|$)", said)
    said = (m.group(1) if m else said) or "no description in its header"
    if not said.startswith(name):
        said = f"{name} — {said}"
    return said if len(said) <= 160 else said[:159].rstrip() + "…"


def stamp(rel, text):
    lang, said, lines = language(text), purpose(rel, text), text.split("\n")
    if lang in ("bash", "sh"):
        # after the header comment block, before the first command
        at = 1
        while at < len(lines) and (not lines[at].strip() or lines[at].lstrip().startswith("#")):
            at += 1
        answer = f"case \"${{1-}}\" in -h|--help) printf '%s\\n' {shlex.quote(said)}; exit 0 ;; esac"
        if lang == "bash":  # a sourced file must not read its caller's arguments
            answer = f'if [ "${{BASH_SOURCE[0]}}" = "$0" ]; then {answer}; fi'
        lines[at:at] = [f"# {MARK}", answer]
    elif lang == "py":
        body = ast.parse(text).body
        at = None
        for i, node in enumerate(body):
            docstring = i == 0 and isinstance(node, ast.Expr) and isinstance(getattr(node, "value", None), ast.Constant)
            if docstring or (isinstance(node, ast.ImportFrom) and node.module == "__future__"):
                continue
            decorated = getattr(node, "decorator_list", None)
            at = (decorated[0].lineno if decorated else node.lineno) - 1
            break
        if at is None:
            return None
        lines[at:at] = [
            f"# {MARK}",
            'if __name__ == "__main__" and __import__("sys").argv[1:2] in (["-h"], ["--help"]):',
            f"    print({said!r})",
            "    raise SystemExit(0)",
        ]
    else:
        at = 1
        while at < len(lines) and (not lines[at].strip() or lines[at].lstrip().startswith(("//", "/*", "*"))):
            at += 1
        if at < len(lines) and re.match(r"""["']use strict["'];?\s*$""", lines[at]):
            at += 1  # a statement before the directive would switch strict mode off
        lines[at:at] = [
            f"// {MARK}",
            f'if (["-h", "--help"].includes(process.argv[2])) {{ console.log({said!r}); process.exit(0); }}',
        ]
    return "\n".join(lines)


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__)
        return 0 if argv else 2
    root = Path(__file__).resolve()
    while root != root.parent and not ((root / ".pi").is_dir() and (root / "RULES").is_dir()):
        root = root.parent
    root = Path(os.environ.get("HELP_LINE_ROOT") or root)
    exempt = exemptions(root)
    action, named = argv[0], argv[1:]
    if action == "--state" and len(named) == 1:
        print(state(named[0], (root / named[0]).read_text(errors="ignore"), exempt))
        return 0
    if action not in ("--check", "--write"):
        print("usage: help-line.py --check | --write [path…] | --state <path>", file=sys.stderr)
        return 2
    judged, lacking = 0, []
    for rel in named or tracked(root):
        text = (root / rel).read_text(errors="ignore")
        got = state(rel, text, exempt)
        judged += got != "not-entry"
        if got == "none":
            lacking.append((rel, text))
    if action == "--check":
        for rel, _ in lacking:
            print(f"  no --help: {rel}", file=sys.stderr)
        print("help_line[1]{judged,lacking,verdict}:")
        print(f'  {judged},{len(lacking)},"{"clean" if not lacking else "run bin/gates/help-line.py --write <path>"}"')
        return 1 if lacking else 0
    written = 0
    for rel, text in lacking:
        new = stamp(rel, text)
        if new is None:
            print(f"  not stamped (no place for it): {rel}", file=sys.stderr)
            continue
        with open(root / rel, "w", encoding="utf-8", errors="surrogateescape", newline="") as handle:
            handle.write(new)
        written += 1
    print(f"help-line: stamped {written} of {len(lacking)}")
    return 0 if written == len(lacking) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
