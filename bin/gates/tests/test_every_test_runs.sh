#!/usr/bin/env bash
# test_every_test_runs.sh — every test_*.sh and *.test.* belongs to exactly one gate (plan 445 item 1).
#
# The fault this fences (P-0131): a PR added test_home_state_doors.sh, it passed, and no gate
# list ran it — so a later change could break it silently. This meta-test reads every gate
# file under bin/gates/checks.d/ (and the check scripts they call in bin/gates/checks/), finds
# the test files each gate runs, and refuses:
#   · a test owned by MORE THAN ONE gate (one test, one gate);
#   · a test no gate runs and not in bin/gates/tests/ungated-tests.txt;
#   · an ungated-tests.txt line that is now gated or no longer exists;
#   · an ungated-tests.txt line ADDED since main (the list may only shrink; a new test must be
#     listed in a gate, not in the legacy list).
#
# Env: EVERY_TEST_ROOT (judge another tree, for the selftest) · EVERY_TEST_LEGACY (override the list)
#      EVERY_TEST_BASE (git ref holding the legacy list; default origin/main when it has one).
# Exit: 0 every test belongs to one gate or the frozen legacy list · 1 a property broke.
set -uo pipefail
ROOT="${EVERY_TEST_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
LEGACY="${EVERY_TEST_LEGACY:-$ROOT/bin/gates/tests/ungated-tests.txt}"
BASE="${EVERY_TEST_BASE:-origin/main}"
python3 - "$ROOT" "$LEGACY" "$BASE" <<'PY'
import fnmatch, glob, os, re, subprocess, sys

root, legacy_path, base = sys.argv[1], sys.argv[2], sys.argv[3]
SKIP_DIRS = {".git", ".yggdrasil", "node_modules", "dist", "build", ".venv", "vendor", "coverage", "__pycache__"}
SKIP_PREFIXES = ("docs/reference/retired/",)

def is_test(name):
    return bool(re.match(r"^test_.*\.sh$", name)) or (".test." in name and not name.endswith(".pyc"))

tests = []
for dp, dns, fns in os.walk(root):
    rel_dp = os.path.relpath(dp, root).replace(os.sep, "/")
    dns[:] = [d for d in dns if d not in SKIP_DIRS]
    if rel_dp == ".":
        rel_dp = ""
    if any((rel_dp + "/").startswith(p) for p in SKIP_PREFIXES):
        continue
    for fn in fns:
        if is_test(fn):
            rel = (rel_dp + "/" + fn) if rel_dp else fn
            tests.append(rel)
tests = sorted(set(tests))

def clean(text):
    out = []
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("#"):
            continue
        out.append(re.sub(r"#.*$", "", line))
    return "\n".join(out)

checks_dir = os.path.join(root, "bin/gates/checks.d")
gates = {}
if os.path.isdir(checks_dir):
    for gf in sorted(os.listdir(checks_dir)):
        if not gf.endswith(".sh"):
            continue
        try:
            text = clean(open(os.path.join(checks_dir, gf), encoding="utf-8", errors="replace").read())
        except OSError:
            continue
        blobs = [text]
        for m in re.findall(r"\$ROOT/(bin/gates/checks/[A-Za-z0-9_.-]+)", text):
            p = os.path.join(root, m)
            if os.path.isfile(p):
                try:
                    blobs.append(clean(open(p, encoding="utf-8", errors="replace").read()))
                except OSError:
                    pass
        gates[gf] = "\n".join(blobs)

owned = {}
test_set = set(tests)
for gf, blob in gates.items():
    hits = set()
    for t in tests:
        pat_path = r"(?<![A-Za-z0-9_.-])" + re.escape(t) + r"(?![A-Za-z0-9_.-])"
        pat_base = r"(?<![A-Za-z0-9_./-])" + re.escape(os.path.basename(t)) + r"(?![A-Za-z0-9_.-])"
        if re.search(pat_path, blob) or re.search(pat_base, blob):
            hits.add(t)
    for tok in re.findall(r"[A-Za-z0-9_./-]*\*[A-Za-z0-9_./*-]*\.(?:test\.[A-Za-z0-9]+|sh)", blob):
        for p in glob.glob(os.path.join(root, tok)):
            rel = os.path.relpath(p, root).replace(os.sep, "/")
            if rel in test_set:
                hits.add(rel)
    for t in hits:
        owned.setdefault(t, set()).add(gf)

legacy = set()
if os.path.isfile(legacy_path):
    for line in open(legacy_path, encoding="utf-8", errors="replace"):
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        legacy.add(s)

failures = []
for t, gs in sorted(owned.items()):
    if len(gs) > 1:
        failures.append(f"owned by {len(gs)} gates: {t} — {', '.join(sorted(gs))} (a test belongs to exactly one gate)")
for t in tests:
    if t not in owned and t not in legacy:
        failures.append(f"UNLISTED test: {t} — add it to a gate in bin/gates/checks.d/ (a new test never goes in ungated-tests.txt)")
for t in sorted(legacy):
    if t in owned:
        failures.append(f"legacy entry is now gated: {t} ({', '.join(sorted(owned[t]))}) — remove it from ungated-tests.txt")
    if not os.path.isfile(os.path.join(root, t)):
        failures.append(f"legacy entry no longer exists: {t} — remove it from ungated-tests.txt")

# the legacy list may only shrink: a PR may not add a line to it
try:
    base_text = subprocess.run(
        ["git", "-C", root, "show", f"{base}:bin/gates/tests/ungated-tests.txt"],
        capture_output=True, text=True, timeout=20)
except Exception:
    base_text = None
if base_text is not None and base_text.returncode == 0:
    base_lines = {s.strip() for s in base_text.stdout.splitlines() if s.strip() and not s.strip().startswith("#")}
    for t in sorted(legacy - base_lines):
        failures.append(f"ungated-tests.txt line added: {t} — list the test in a gate instead (the legacy list only shrinks)")

unlisted_n = sum(1 for t in tests if t not in owned and t not in legacy)
print(f"every_test_runs[{len(tests)}]{{owned,legacy,unlisted,multi}}:")
print(f'  "{len(owned)}","{len(legacy)}","{unlisted_n}","{sum(1 for t, gs in owned.items() if len(gs) > 1)}"')
if failures:
    print(f"test_every_test_runs: {len(failures)} finding(s)", file=sys.stderr)
    for f in failures:
        print("  " + f, file=sys.stderr)
    sys.exit(1)
print("test_every_test_runs: every live test belongs to one gate or the frozen legacy list")
PY
