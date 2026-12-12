#!/usr/bin/env bash
# test_check_rollup.sh — the newest check row per name is the one judged (2026-12-12).
#
# Measured on #1101 and #1098: a body-only mend re-runs the gate on the SAME sha, so the answer to
# "is this head green?" was one success and one failure under the same name. GitHub shows the
# newest; the seal road must judge the same row, or a mend that worked is refused for ever.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0

say() { printf '%s\n' "$*"; }
ok() { say "ok   — $*"; }
no() { say "FAIL — $*"; fail=$((fail + 1)); }

# 1 · the rule, proved on planted rows
if out="$(python3 "$ROOT/bin/forge/check-rollup.py" --selftest 2>&1)"; then ok "$out"; else no "the selftest: $out"; fi

# 2 · the CLI: a newer success wins over an older failure, and the other names survive
cat >"$T/roll.json" <<'JSON'
[{"name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","completedAt":"2026-12-12T10:35:00Z","id":2},
 {"name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE","completedAt":"2026-12-12T10:00:12Z","id":1},
 {"name":"gitleaks","status":"COMPLETED","conclusion":"SUCCESS","completedAt":"2026-12-12T10:20:40Z","id":3}]
JSON
got="$(python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/roll.json")"
want='[{"name": "whole-tree", "status": "COMPLETED", "conclusion": "SUCCESS", "completedAt": "2026-12-12T10:35:00Z", "id": 2}, {"name": "gitleaks", "status": "COMPLETED", "conclusion": "SUCCESS", "completedAt": "2026-12-12T10:20:40Z", "id": 3}]'
[ "$got" = "$want" ] && ok "the CLI keeps the newest row per name" || no "the CLI answered: $got"

# 3 · a NEWER red is never hidden by an older green
cat >"$T/red.json" <<'JSON'
[{"name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","completedAt":"2026-12-12T10:35:00Z","id":2},
 {"name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE","completedAt":"2026-12-12T11:10:00Z","id":9}]
JSON
if python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/red.json" | grep -q '"conclusion": "FAILURE"'; then
  ok "a newer red stays red"
else
  no "a newer red was hidden by an older green"
fi

# 4 · the seal door reads the rollup through this file, on both of its roads
if grep -q 'check-rollup.py' "$ROOT/bin/agents/pr-seal.sh"; then
  n="$(grep -c 'check-rollup.py' "$ROOT/bin/agents/pr-seal.sh")"
  [ "$n" -ge 2 ] && ok "pr-seal reads the newest row on both roads ($n callers)" \
                 || no "pr-seal names check-rollup only $n time(s) — one road still walks every row"
else
  no "pr-seal does not read the rollup through check-rollup.py"
fi

[ "$fail" -eq 0 ] && say "check-rollup.test: all ok" || say "check-rollup.test: $fail failure(s)"
exit $([ "$fail" -eq 0 ] && echo 0 || echo 1)
