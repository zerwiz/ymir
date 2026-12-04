#!/usr/bin/env python3
# card:
#   id: script-audit
#   does: find shell that fails without saying so: set -e with no trap, fatal bare grep, ignored state writes
#   when: silent script failure; set -e without trap; which scripts stop silently; harden scripts
#   run: bin/gates/script-audit.py --list errexit-no-trap
#   effect: read
#   test: bin/gates/tests/test_script_audit.sh
# end card
"""script-audit.py — the read-only scan for shell that fails without saying so (plan 389, phase 1).

    bin/gates/script-audit.py [--root DIR] [--list KIND] [--markdown FILE] [PATH ...]

It reads every shell script (all of them, or the PATHs given) and reports. It changes nothing and runs
none of them. Exit 0 the scan ran (findings are a report, not a verdict) · 2 it could not scan.

The last line is a positive marker with counts; a reader greps for it, because "no error found" is
never a pass (plan 387).

These are line-level heuristics over source text. A finding is a place to read, not a proven bug.
"""
import argparse
import os
import re
import subprocess
import sys

KINDS = {
    "duplicate-function": "a function defined twice at top level: the later one silently replaces the earlier",
    "errexit-no-trap": "`set -e` with no ERR trap: an unguarded failure ends the script with no message",
    "fatal-bare-grep": "under `set -e`, a grep whose no-match ends the script",
    "unguarded-state-write": "no `set -e`, and a state write whose failure is ignored",
    "parks-without-notify": "records work as parked or blocked, and the file calls no notify road",
    "syntax-error": "`bash -n` refuses the file",
}

HEREDOC = re.compile(r"(?<!<)<<(?!<)-?\s*\\?(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
ERREXIT = re.compile(r"^\s*set\s+(?:-[a-zA-Z]*e[a-zA-Z]*\b|.*-o\s+errexit)")
ERRTRAP = re.compile(r"^\s*trap\s+.*\bERR\b")
# sourcing the one loud-stop helper installs the ERR trap (plan 389, phase 2)
LOUDSTOP = re.compile(r"^\s*(?:\.|source)\s+.*\bloud-stop\.sh\b")
FUNC = re.compile(r"^(?:function\s+([A-Za-z_][\w:.-]*)\s*(?:\(\s*\))?|([A-Za-z_][\w:.-]*)\s*\(\s*\))\s*(?:\{|\(|$)")
BARE_GREP = re.compile(r"^\s*(?:(?:local\s+|export\s+)?[A-Za-z_]\w*=\"?\$\(\s*)?grep\s")
BARE_ASSIGN_DECL = re.compile(r"^\s*(?:local|export|readonly|declare)\s")
STATE_WRITE = re.compile(r"(?<![<0-9&>])>{1,2}\s*\"?\$\{?(?:[A-Z_]*STATE[A-Z_]*|[A-Z_]*LEDGER[A-Z_]*|[A-Z_]*QUEUE[A-Z_]*)\}?")
PARKS = re.compile(r"""(?:echo|printf)\b.*\b(?:parked|blocked|needs-decision|escalat\w*)\b.*>{1,2}\s*["$/\w]""")
NOTIFY = re.compile(r"notify|reply\.sh|rodd-arm\.sh|fleet-tell|arm-send|eindri-acclaim|eindri-send|veil\.sh|wake")


def scripts(root, paths):
    if paths:
        return [p if os.path.isabs(p) else os.path.join(root, p) for p in paths]
    try:
        out = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, check=True).stdout
        names = [n for n in out.decode("utf-8", "replace").split("\0") if n]
    except (OSError, subprocess.CalledProcessError):
        names = [os.path.relpath(os.path.join(d, f), root) for d, _, fs in os.walk(root) for f in fs]
    found = []
    for n in sorted(names):
        full = os.path.join(root, n)
        if not os.path.isfile(full) or os.path.islink(full):
            continue
        if n.endswith(".sh") or ("." not in os.path.basename(n) and _shebang_is_shell(full)):
            found.append(full)
    return found


def _shebang_is_shell(path):
    try:
        with open(path, "rb") as fh:
            first = fh.readline(120)
    except OSError:
        return False
    return first.startswith(b"#!") and re.search(rb"\b(?:ba|z)?sh\b", first) is not None


def code_lines(text):
    """(number, line) for shell code only: comments and heredoc bodies are skipped."""
    end = None
    for number, line in enumerate(text.split("\n"), 1):
        if end is not None:
            if line.strip() == end:
                end = None
            continue
        if line.lstrip().startswith("#"):
            continue
        yield number, line
        opened = HEREDOC.search(line)
        if opened and "((" not in line:
            end = opened.group(2)


def audit(path):
    """[(kind, line, detail)] for one script."""
    with open(path, encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    lines = list(code_lines(text))
    errexit_at = next((n for n, l in lines if ERREXIT.match(l)), 0)
    trapped = any(ERRTRAP.match(l) or LOUDSTOP.match(l) for _, l in lines)
    found, seen = [], {}
    for number, line in lines:
        fn = FUNC.match(line)
        if fn:
            name = fn.group(1) or fn.group(2)
            if name in seen:
                found.append(("duplicate-function", number, f"{name}() also at line {seen[name]}"))
            seen[name] = number
    if errexit_at and not trapped:
        found.append(("errexit-no-trap", errexit_at, "set -e, no ERR trap"))
    previous = ""
    for number, line in lines:
        continued = previous.rstrip().endswith(("\\", "|", "&&", "||"))
        previous = line
        if errexit_at and number > errexit_at and not continued and BARE_GREP.match(line) \
                and not BARE_ASSIGN_DECL.match(line) and "||" not in line and "&&" not in line \
                and not line.rstrip().endswith(("\\", "|")):
            found.append(("fatal-bare-grep", number, line.strip()[:100]))
        if not errexit_at and STATE_WRITE.search(line) and "||" not in line and "&&" not in line \
                and not re.match(r"^\s*(?:if|while|elif|!)\s", line):
            found.append(("unguarded-state-write", number, line.strip()[:100]))
    if not any(NOTIFY.search(l) for _, l in lines):
        for number, line in lines:
            if PARKS.search(line):
                found.append(("parks-without-notify", number, line.strip()[:100]))
    first = text.split("\n", 1)[0]
    if "zsh" not in first:
        check = subprocess.run(["bash", "-n", path], capture_output=True, text=True)
        if check.returncode != 0:
            found.append(("syntax-error", 0, (check.stderr.strip().split("\n") or [""])[0][-120:]))
    return found


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", default=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
    ap.add_argument("--list", choices=sorted(KINDS) + ["all"], help="print every finding of this kind")
    ap.add_argument("--markdown", help="write the report to this file")
    ap.add_argument("paths", nargs="*")
    a = ap.parse_args(argv)
    files = scripts(a.root, a.paths)
    if not files:
        print(f"script-audit: no shell script found under {a.root}", file=sys.stderr)
        return 2
    rows = []
    for f in files:
        try:
            rows += [(k, os.path.relpath(f, a.root), n, d) for k, n, d in audit(f)]
        except OSError as e:
            print(f"script-audit: cannot read {f}: {e}", file=sys.stderr)
            return 2
    counts = {k: (sum(1 for r in rows if r[0] == k), len({r[1] for r in rows if r[0] == k})) for k in KINDS}
    print(f"script_audit[{len(KINDS)}]{{kind,findings,files}}:")
    for k, (n, nf) in counts.items():
        print(f'  "{k}",{n},{nf}')
    if a.list:
        for k, f, n, d in rows:
            if a.list in ("all", k):
                print(f"{k}\t{f}:{n}\t{d}")
    if a.markdown:
        with open(a.markdown, "w", encoding="utf-8") as out:
            out.write(f"# Script audit: {len(files)} shell scripts scanned\n\n")
            out.write("A finding is a place to read, not a proven bug.\n\n| Kind | Findings | Files | Meaning |\n|---|---|---|---|\n")
            for k, (n, nf) in counts.items():
                out.write(f"| {k} | {n} | {nf} | {KINDS[k]} |\n")
            for k in KINDS:
                these = [r for r in rows if r[0] == k]
                if these:
                    out.write(f"\n## {k}\n\n" + "".join(f"- `{f}:{n}` {d.replace('`', chr(39))}\n" for _, f, n, d in these))
    print(f"script-audit: OK scanned={len(files)} findings={len(rows)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
