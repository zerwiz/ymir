#!/usr/bin/env bash
# test_registry_writers.sh — every writer of a YAML registry parses before and after, and refuses a file
# that would stop loading (plan 442, P-0096, P-0174).
#
#   bash bin/records/tests/test_registry_writers.sh
# Exit: 0 every case holds · 1 a case failed.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/records/projects.sh"
pass=0; fail=0
t() { local n="$1"; shift; if "$@"; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/u" YMIR_HOME="$T/home" YMIR_SEAT=seat-a YMIR_PROJECTS_DIR="$T/code" PROJECTS_MIN_FREE_GB=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
export GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$HOME" "$YMIR_HOME/hodd/identity" "$T/app" "$T/app2"
git -C "$T/app" init -q; git -C "$T/app" commit -q --allow-empty -m base
git -C "$T/app2" init -q; git -C "$T/app2" commit -q --allow-empty -m base
REG="$YMIR_HOME/hodd/identity/projects.yaml"
cat >"$REG" <<'YAML'
projects:
- id: alpha
  name: Alpha
  realm: work
plan_shelves:
  work: svartalfaheim/work/plans
marketing_publisher:
  channel: none
YAML

out="$(bash "$DOOR" add "$T/app" --id beta --no-clone 2>&1)"; rc=$?
t "add succeeds under projects:" bash -c '[ "$1" -eq 0 ]' _ "$rc"
t "the new row sits under projects: before the next top-level key" bash -c "python3 - \"$REG\" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
assert [r['id'] for r in doc['projects']] == ['alpha', 'beta'], doc['projects']
assert 'work' in doc['plan_shelves'] and doc['marketing_publisher']['channel'] == 'none'
PY"
t "add does not append a second top-level entry at EOF" bash -c "! tail -3 \"$REG\" | grep -q '^- id: beta' || tail -6 \"$REG\" | grep -q '^marketing_publisher:'"

# a registry already broken at EOF: the writer refuses and leaves it exactly as it was
printf '\nbroken: [unclosed\n' >>"$REG"
before="$(cat "$REG")"
out="$(bash "$DOOR" add "$T/app2" --id gamma --no-clone 2>&1)"; rc=$?
t "an invalid registry is refused" [ "$rc" -ne 0 ]
t "the refusal says nothing was written" bash -c 'grep -q "refused to write" <<<"$1"' _ "$out"
t "the registry is untouched" [ "$(cat "$REG")" = "$before" ]

# project_clone.set_clone also refuses to write an invalid registry
python3 - "$ROOT" "$REG" <<'PY'
import sys, pathlib
sys.path.insert(0, str(pathlib.Path(sys.argv[1]) / "bin" / "records"))
import project_clone as pc
try:
    pc.set_clone("alpha", "seat-a", "/tmp/somewhere")
except SystemExit as why:
    sys.exit(0 if why.code == 1 else 1)
raise SystemExit("set_clone did not refuse the invalid registry")
PY
t "set_clone refuses an invalid registry" [ $? -eq 0 ]

printf 'passed: %d  failed: %d\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
