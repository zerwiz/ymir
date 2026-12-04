#!/usr/bin/env bash
# test_report_struct.sh — a worker's final report as fields (plan 395 item 11).
#   1. a report with a Record and Evidence gets one JSON block, with the right where, pr, tests and evidence
#   2. appending twice adds nothing; `read` returns the fields; an old report is read the old way and marked legacy
#   3. the schema refuses a bad status, a bad where and a missing field
#   4. the real terminal act ends its report with the block
set -u
ROOT="$(dirname "$(dirname "$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")")")"
RS="$ROOT/bin/agents/report_struct.py"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }
eq()  { [ "$2" = "$3" ] && ok "$1" || bad "$1" "got '$2', wanted '$3'"; }
field() { python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); print(eval(sys.argv[1]))' "$1"; }

cat > "$W/r.md" <<'R'
done: shipped https://github.com/example/repo/pull/12

## Evidence

1. `bash t.sh` — exit 0

```
ok
```

2. `bash u.sh` — exit 1

```
no
```

## Record

commit: abc1234 a change
branch: eindri/x
repo: /tmp/x
machine: m
where: pushed
R
python3 -I "$RS" append "$W/r.md" done "shipped https://github.com/example/repo/pull/12"
out="$(python3 -I "$RS" read "$W/r.md")"
eq "status" "$(printf '%s' "$out" | field 'd["status"]')" done
eq "where" "$(printf '%s' "$out" | field 'd["where"]')" pushed
eq "pr" "$(printf '%s' "$out" | field 'd["pr"]')" "https://github.com/example/repo/pull/12"
eq "tests counted" "$(printf '%s' "$out" | field '(d["tests"]["passed"], d["tests"]["failed"])')" "(1, 1)"
eq "evidence keeps each command and exit" "$(printf '%s' "$out" | field 'd["evidence"][1]')" "{'command': 'bash u.sh', 'exit': 1}"
python3 -I "$RS" append "$W/r.md" done ""
eq "a second append adds nothing" "$(grep -c '^```json report' "$W/r.md")" 1

printf 'done: old\n\nwhere: local only\n' > "$W/old.md"
out="$(python3 -I "$RS" read "$W/old.md")"
eq "an old report is marked legacy" "$(printf '%s' "$out" | field 'd["legacy"]')" True
eq "an old report still gives its where" "$(printf '%s' "$out" | field 'd["where"]')" "local only"

printf '{"version":1,"status":"great","where":"mars","pr":"","tests":{"passed":1,"failed":0},"evidence":[]}' > "$W/b.json"
o="$(python3 -I "$RS" check "$W/b.json")"; rc=$?
if [ "$rc" = 1 ]; then case "$o" in *status*where*) ok "a bad status and a bad where are named" ;; *) bad "named" "$o" ;; esac; else bad "bad rc" "$rc"; fi
printf '{"version":1}' > "$W/m.json"; python3 -I "$RS" check "$W/m.json" >/dev/null; eq "a missing field fails" "$?" 1
python3 -I "$RS" read "$W/r.md" > "$W/ok.json"; python3 -I "$RS" check "$W/ok.json" >/dev/null; eq "what append wrote passes the schema" "$?" 0
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$ROOT/config/report.schema.json" && ok "the shipped schema is JSON"

# the real act, in a scratch repository, with every door of the act pointed at nothing (the recipe of test_acclaim_evidence)
st="$W/state"; repo="$W/repo"; mkdir -p "$st" "$repo"
git -C "$repo" init -q -b main && git -C "$repo" -c user.email=a@example.org -c user.name=ada commit -q --allow-empty -m base
git -C "$repo" checkout -q -b eindri/t1 && git -C "$repo" -c user.email=a@example.org -c user.name=ada commit -q --allow-empty -m work
printf 'mode=local-only\nworktree=%s\n' "$repo" >"$st/t1.meta"
env "BROKK_STATE_OVERRIDE=$st" YMIR_AUTO_REVIEW=off YMIR_NO_INJECT=1 YMIR_REPLY_AUTO=0 VEIL_PR_CHECKS=off "YMIR_ACCLAIM_WELL=$W/no-well" \
  "VEIL_TELL_DOOR=$W/none" "VEIL_PANE_DOOR=$W/none" "VEIL_REPLY_DOOR=$W/none" \
  bash "$ROOT/bin/agents/eindri-acclaim.sh" t1 --terminal done --evidence "echo 3 passed" --line "built it" >/dev/null 2>&1
rep="$st/eindri-reports/t1.md"
if [ -f "$rep" ] && grep -q '^```json report' "$rep"; then ok "the terminal act ends its report with the block"; else bad "act" "$(cat "$rep" 2>/dev/null | tail -5)"; fi
eq "and the block says where the commit is" "$(python3 -I "$RS" read "$rep" | field 'd["where"]')" "local only"

[ "$fail" = 0 ] && printf 'test_report_struct: all passed\n' || { printf 'test_report_struct: FAILED\n'; exit 1; }
