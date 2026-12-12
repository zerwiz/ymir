#!/usr/bin/env bash
# The inventory reads each text once and answers "who names this door" exactly as before, inside its budget (plan 409 §5).
#
# Measured 2026-12-12: `inventory.sh` (the `python3 - <tree> write` the box watch saw at 320 MB and a full core, once per
# worktree the weave touched) took 73 s and 340 MB on this tree. Every door re-read every other door from disk
# (2.8 million reads), and the corpus was one joined string that one non-ASCII character made four bytes a
# character (172 MB). Now each text is read once and reduced to the door names it holds. This test proves:
#   1. the callers, tested and import verdicts are the ones a plain `name in text` gives, on a fixture built to
#      catch the edge cases (a name inside a longer name, a path, non-ASCII text, an import phrase);
#   2. on this tree, `--check` stays inside its budget: 45 s and 200 MB (9 s and 130 MB measured).
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }

# ── 1. a fixture where the edges live ──────────────────────────────────────────
f="$t/repo"; mkdir -p "$f/.pi" "$f/RULES" "$f/bin/a" "$f/bin/b" "$f/bin/c" "$f/tools/tests" "$f/.agents/backend"
cd "$f" && git init -q && git config user.email t@t && git config user.name t
printf '#!/usr/bin/env bash\n# foo — a door.\necho foo\n' > bin/a/foo.sh
printf '#!/usr/bin/env bash\n# x-foo — a door whose name holds foo.sh.\necho\n' > bin/a/x-foo.sh
printf '#!/usr/bin/env bash\n# caller — names doors in paths and in prose.\nbash bin/a/x-foo.sh   # → déjà vu\n' > bin/b/caller.sh
printf '#!/usr/bin/env bash\n# quiet — named by nobody.\n:\n' > bin/b/quiet.sh
printf '#!/usr/bin/env python3\n"""helper_mod — a module others import."""\n' > bin/c/helper_mod.py
printf '#!/usr/bin/env python3\n"""lonely_mod — a module nobody imports."""\n' > bin/c/lonely_mod.py
printf 'from x.y import helper_mod\n# exercises quiet.sh — ✓\n' > tools/tests/test_x.py
printf '# backend\n' > .agents/backend/fm-thing.sh
git add -A && git commit -qm fixture
cd "$root"
bash "$root/bin/gates/inventory.sh" --root "$f" >/dev/null 2>"$t/err" || bad "the inventory ran on the fixture ($(tail -2 "$t/err"))"
# the oracle: the plain substring answer, per door, over the same tracked texts
python3 - "$f" > "$t/oracle" <<'PY'
import subprocess, sys
from pathlib import Path
r = Path(sys.argv[1])
files = [p for p in subprocess.run(["git", "ls-files", "bin"], cwd=r, capture_output=True, text=True).stdout.split()
         if not p.endswith(("README.md", "INDEX.md", "CAPABILITIES.md"))]
text = {p: (r / p).read_text(errors="ignore")[:200000] for p in files}
for p in files:
    name = Path(p).name
    print(name, sum(1 for o in files if o != p and name in text[o]))
PY
while read -r name want; do
  got="$(grep -rh "^  \"$name\"," "$f/bin" --include=INDEX.md 2>/dev/null | head -1 | awk -F'",' '{print $6}' | cut -d, -f1)"
  [ "$got" = "$want" ] && ok "$name: $want caller(s), as a plain scan says" || bad "$name: callers $got, a plain scan says $want"
done < "$t/oracle"
row() { grep -rh "^  \"$1\"," "$f/bin" --include=INDEX.md | head -1; }
row quiet.sh | grep -q '"tested"' && ok "quiet.sh is tested (named by a test, beside a check mark)" || bad "quiet.sh: $(row quiet.sh)"
row helper_mod.py | grep -q '"no-caller"' && bad "helper_mod.py is imported but read as no-caller" || ok "helper_mod.py is imported, so it has a caller"
row lonely_mod.py | grep -q '"no-caller"' && ok "lonely_mod.py, imported by nobody, is no-caller" || bad "lonely_mod.py: $(row lonely_mod.py)"

# ── 2. the budget, on this tree ────────────────────────────────────────────────
read -r secs mb <<<"$(python3 - "$root" <<'PY'
import resource, subprocess, sys, time
t = time.monotonic()
subprocess.run(["bash", f"{sys.argv[1]}/bin/gates/inventory.sh", "--check"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
print(round(time.monotonic() - t, 1), resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss // 1024)
PY
)"
python3 -c "import sys; sys.exit(0 if $secs <= 45 else 1)" && ok "--check on this tree took ${secs} s (budget 45 s)" || bad "--check took ${secs} s, over its 45 s budget"
[ "$mb" -le 200 ] && ok "--check held ${mb} MB at most (budget 200 MB)" || bad "--check held ${mb} MB, over its 200 MB budget"
exit "$fail"
