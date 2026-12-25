#!/usr/bin/env bash
# forkcount.sh — a tool reads a list once: forks must not grow with N (plan 448).
#
# Every hot-path tool (gates, clocks, doors, healthchecks) has a row in config/fork-budget.yaml.
# The row names a fixture that builds a tree of N items, and the tool command to run over it.
# forkcount runs the tool at N and 10N under `strace -f` (counting clone/clone3/fork/vfork) and
# fails when the process count grows with N or exceeds the row's budget.
#
#   bin/gates/forkcount.sh                 # all rows
#   bin/gates/forkcount.sh --row <name>    # one row
#   bin/gates/forkcount.sh --list          # rows only
#   bin/gates/forkcount.sh --check         # the default verb, named for the gates that call it
#   bin/gates/forkcount.sh --config FILE   # another budget file (tests)
#   bin/gates/forkcount.sh --require       # a row that cannot be measured is a failure, not a SKIP
#                                          # (FORKCOUNT_REQUIRE=1 does the same; a seat that proves a candidate sets it)
#
# Env: FORKCOUNT_STRACE=<path> names the strace to use (a test points it at nothing to prove the missing case).
# Exit: 0 all rows pass (or a row could not be measured and says SKIP — loudly, with the NOT MEASURED line)
#       1 a row failed or its fixture failed · 2 usage · 3 --require and a row could not be measured.
# card:
#   id: forkcount
#   does: measure a tool's process count at N and 10N items under strace and fail when forks grow with N
#   when: a tool forks per item; fork budget; burst loop; process storm; forkcount
#   run: bin/gates/forkcount.sh --row capabilities
#   effect: read
#   test: bin/gates/tests/test_fork_budget.sh
# end card
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT" || exit 2
exec python3 - "$ROOT" "$@" <<'PY'
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(sys.argv[1])
args = sys.argv[2:]
CONFIG = ROOT / "config" / "fork-budget.yaml"
ROW = ""
LIST = False
REQUIRE = os.environ.get("FORKCOUNT_REQUIRE", "") not in ("", "0")
i = 0
while i < len(args):
    a = args[i]
    if a in ("-h", "--help"):
        print("forkcount.sh [--check] [--row NAME] [--list] [--require] [--config FILE]")
        raise SystemExit(0)
    if a == "--config":
        CONFIG = Path(args[i + 1])
        i += 2
        continue
    if a == "--row":
        ROW = args[i + 1]
        i += 2
        continue
    if a == "--list":
        LIST = True
        i += 1
        continue
    if a == "--check":
        i += 1
        continue
    if a == "--require":
        REQUIRE = True
        i += 1
        continue
    print(f"forkcount: unknown flag {a}", file=sys.stderr)
    raise SystemExit(2)

if not CONFIG.is_file():
    print(f"forkcount: budget file missing: {CONFIG}", file=sys.stderr)
    raise SystemExit(2)


def load_rows(path: Path):
    rows = {}
    cur = None
    in_tools = False
    for raw in path.read_text(encoding="utf-8").splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        m = re.match(r"^(\s*)([A-Za-z0-9_-]+):\s*(.*)$", raw)
        if not m:
            continue
        indent, key, value = len(m.group(1)), m.group(2), m.group(3).strip()
        if indent == 0:
            in_tools = key == "tools"
            cur = None
            continue
        if not in_tools:
            continue
        if indent == 2 and value == "":
            cur = key
            rows[cur] = {}
            continue
        if indent >= 4 and cur:
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            rows[cur][key] = value
    return rows


rows = load_rows(CONFIG)
if ROW:
    if ROW not in rows:
        print(f"forkcount: no row named {ROW}", file=sys.stderr)
        raise SystemExit(2)
    rows = {ROW: rows[ROW]}
if LIST:
    for name, row in rows.items():
        print(f"{name}\tfixture={row.get('fixture', '')}\trun={row.get('run', '')}\tn={row.get('n', '')}\tbudget={row.get('budget', '')}\tslack={row.get('slack', '5')}")
    raise SystemExit(0)

STRACE = os.environ.get("FORKCOUNT_STRACE")
if STRACE is None:
    STRACE = shutil.which("strace")
elif not (STRACE and os.access(STRACE, os.X_OK)):
    STRACE = None
SKIPPED = []
TRACE_RE = re.compile(r"^\s*\d+\s+(clone3?|fork|vfork)\(")
UNAVAILABLE = ""


def run_count(template, root, n):
    cmd = template.replace("{root}", shlex.quote(str(root))).replace("{n}", str(n))
    trace = Path(tempfile.mkstemp(prefix="forkcount-", suffix=".trace")[1])
    try:
        proc = subprocess.run(
            [STRACE, "-f", "-e", "trace=clone,clone3,fork,vfork", "-o", str(trace), "bash", "-c", cmd],
            cwd=ROOT, capture_output=True, text=True, timeout=120)
        text = trace.read_text(encoding="utf-8", errors="replace") if trace.is_file() else ""
        count = sum(1 for line in text.splitlines() if TRACE_RE.match(line))
        return count, proc.returncode, proc.stderr
    finally:
        trace.unlink(missing_ok=True)


def run_fixture(template, root, n):
    cmd = template.replace("{root}", shlex.quote(str(root))).replace("{n}", str(n))
    proc = subprocess.run(["bash", "-c", cmd], cwd=ROOT, capture_output=True, text=True, timeout=120)
    return proc.returncode, proc.stderr


print(f"forkcount[{len(rows)}]{{tool,result,forks_n,forks_10n,budget,slack}}:")
failed = False
for name, row in rows.items():
    try:
        fixture = row["fixture"]
        command = row["run"]
        n = int(row.get("n", "4"))
        budget = int(row.get("budget", "80"))
        slack = int(row.get("slack", "5"))
    except (KeyError, ValueError) as exc:
        print(f'  "{name}","FAIL","0","0","0","0"')
        print(f"forkcount: {name}: bad row: {exc}", file=sys.stderr)
        failed = True
        continue
    if not STRACE:
        print(f'  "{name}","SKIP","0","0","{budget}","{slack}"')
        print("forkcount: strace is not installed — the budget cannot be measured here", file=sys.stderr)
        SKIPPED.append(name)
        continue
    roots = []
    try:
        counts = {}
        ok = True
        for factor in (1, 10):
            size = n * factor
            root = Path(tempfile.mkdtemp(prefix=f"forkcount-{name}-"))
            roots.append(root)
            rc, err = run_fixture(fixture, root, size)
            if rc != 0:
                print(f'  "{name}","FAIL","0","0","{budget}","{slack}"')
                print(f"forkcount: {name}: fixture failed at n={size} (exit {rc}): {err.strip()[:300]}", file=sys.stderr)
                failed = True
                ok = False
                break
            count, crc, cerr = run_count(command, root, size)
            if crc != 0 and "Operation not permitted" in (cerr or ""):
                print(f'  "{name}","SKIP","0","0","{budget}","{slack}"')
                print("forkcount: ptrace is refused here — the budget cannot be measured", file=sys.stderr)
                UNAVAILABLE = "ptrace"
                SKIPPED.append(name)
                ok = False
                break
            if crc != 0:
                print(f'  "{name}","FAIL","0","0","{budget}","{slack}"')
                print(f"forkcount: {name}: command failed at n={size} (exit {crc}): {(cerr or '').strip()[:300]}", file=sys.stderr)
                failed = True
                ok = False
                break
            counts[size] = count
        if not ok:
            continue
        c1, c10 = counts[n], counts[n * 10]
        grew = c10 > c1 + slack
        over = c10 > budget
        result = "FAIL" if (grew or over) else "PASS"
        print(f'  "{name}","{result}","{c1}","{c10}","{budget}","{slack}"')
        if result == "FAIL":
            why = []
            if grew:
                why.append(f"forks grew with N ({c1} → {c10}, allowed +{slack})")
            if over:
                why.append(f"over budget ({c10} > {budget})")
            print(f"forkcount: {name} FAIL — " + "; ".join(why), file=sys.stderr)
            failed = True
    finally:
        for root in roots:
            shutil.rmtree(root, ignore_errors=True)
if SKIPPED:
    print(f"forkcount: NOT MEASURED on this machine: {', '.join(SKIPPED)} — "
          f"install strace (or allow ptrace) so the budget is proven here; a green here proves nothing for these rows",
          file=sys.stderr)
    if REQUIRE:
        print("forkcount: --require: a row that cannot be measured is a failure", file=sys.stderr)
        raise SystemExit(3)
raise SystemExit(1 if failed else 0)
PY
