#!/usr/bin/env bash
# test_check_rollup.sh — the newest check row per (workflow, name) is the one judged (2026-12-12).
#
# Measured on #1101 and #1098: a body-only mend re-runs the gate on the SAME sha, so the answer to
# "is this head green?" was one success and one failure under the same job. GitHub shows the newest;
# the seal road must judge the same row, or a mend that worked is refused for ever.
#
# Measured again by the judge on #1113, and wrong three times: `completedAt` is `0001-01-01` on a
# running row, and `startedAt` is `0001-01-01` on a QUEUED one (so either key hid a check that had
# not answered under an older green), and a job name alone is not a check (two workflows may carry
# the same one). All three are pinned below.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0

say() { printf '%s\n' "$*"; }
ok() { say "ok   — $*"; }
no() { say "FAIL — $*"; fail=$((fail + 1)); }

# 1 · the rule, proved on planted rows
if out="$(python3 "$ROOT/bin/forge/check-rollup.py" --selftest 2>&1)"; then ok "$out"; else no "the selftest: $out"; fi

# 2 · the CLI: a newer success wins over an older failure, and other checks survive untouched
cat >"$T/roll.json" <<'JSON'
[{"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-12T10:20:18Z","completedAt":"2026-12-12T10:35:00Z"},
 {"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE","startedAt":"2026-12-12T09:40:05Z","completedAt":"2026-12-12T10:00:12Z"},
 {"__typename":"StatusContext","context":"gitleaks","state":"SUCCESS"}]
JSON
got="$(python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/roll.json")"
want='[{"workflowName": "The gate", "name": "whole-tree", "status": "COMPLETED", "conclusion": "SUCCESS", "startedAt": "2026-12-12T10:20:18Z", "completedAt": "2026-12-12T10:35:00Z"}, {"__typename": "StatusContext", "context": "gitleaks", "state": "SUCCESS"}]'
[ "$got" = "$want" ] && ok "the CLI keeps the newest row per check" || no "the CLI answered: $got"

# 3 · a NEWER red is never hidden by an older green
cat >"$T/red.json" <<'JSON'
[{"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-12T10:20:18Z","completedAt":"2026-12-12T10:35:00Z"},
 {"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE","startedAt":"2026-12-12T11:00:00Z","completedAt":"2026-12-12T11:10:00Z"}]
JSON
if python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/red.json" | grep -q '"conclusion": "FAILURE"'; then
  ok "a newer red stays red"
else
  no "a newer red was hidden by an older green"
fi

# 4 · a newer RUNNING row is not hidden by an older green (gh stamps its completedAt 0001-01-01)
cat >"$T/run.json" <<'JSON'
[{"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-12T10:20:18Z","completedAt":"2026-12-12T10:35:00Z"},
 {"workflowName":"The gate","name":"whole-tree","status":"IN_PROGRESS","conclusion":"","startedAt":"2026-12-12T11:30:00Z","completedAt":"0001-01-01T00:00:00Z"}]
JSON
if python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/run.json" | grep -q '"status": "IN_PROGRESS"'; then
  ok "a newer running row wins over an older green"
else
  no "a newer running row was hidden by an older green"
fi

# 5 · a QUEUED row (both stamps 0001-01-01) is never hidden by an older green: the door waits
cat >"$T/queued.json" <<'JSON'
[{"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-12T10:20:18Z","completedAt":"2026-12-12T10:35:00Z"},
 {"workflowName":"The gate","name":"whole-tree","status":"QUEUED","conclusion":"","startedAt":"0001-01-01T00:00:00Z","completedAt":"0001-01-01T00:00:00Z"}]
JSON
if python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/queued.json" | grep -q '"status": "QUEUED"'; then
  ok "an unrun (queued) check wins over an older green"
else
  no "an unrun (queued) check was hidden by an older green"
fi

# 6 · the same job name in another workflow is another check, never a hidden one
cat >"$T/two.json" <<'JSON'
[{"workflowName":"The gate","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-12T10:20:18Z","completedAt":"2026-12-12T10:35:00Z"},
 {"workflowName":"Ymir secret scan","name":"whole-tree","status":"COMPLETED","conclusion":"FAILURE","startedAt":"2026-12-12T10:20:20Z","completedAt":"2026-12-12T10:20:50Z"}]
JSON
n="$(python3 "$ROOT/bin/forge/check-rollup.py" latest "$T/two.json" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')"
[ "$n" = 2 ] && ok "two workflows, one job name: two rows kept" || no "a same-named job in another workflow was folded away ($n row(s))"

# 7 · the seal door reads the rollup through this file, on both of its roads
if grep -q 'check-rollup.py' "$ROOT/bin/agents/pr-seal.sh"; then
  m="$(grep -c 'check-rollup.py' "$ROOT/bin/agents/pr-seal.sh")"
  [ "$m" -ge 2 ] && ok "pr-seal reads the newest row on both roads ($m callers)" \
                 || no "pr-seal names check-rollup only $m time(s) — one road still walks every row"
else
  no "pr-seal does not read the rollup through check-rollup.py"
fi

[ "$fail" -eq 0 ] && say "check-rollup.test: all ok" || say "check-rollup.test: $fail failure(s)"
exit $([ "$fail" -eq 0 ] && echo 0 || echo 1)
