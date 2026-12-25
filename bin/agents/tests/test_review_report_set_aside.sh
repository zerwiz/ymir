#!/usr/bin/env bash
# test_review_report_set_aside.sh — a judge never sits down to a report it has not read (plan 459, fix 3).
#
# WHY (measured 2026-12-25). The review id is the same for every head of a PR, so the report shelf
# state/eindri-reports/<review-id>.md already held the last judge's verdict when the next judge sat. Claude Code
# refuses a Write to a file it has not Read, and 130 judge Writes in 30 days were refused that way.
#
# What this proves, by cutting the set-aside block out of eindri-review-spawn.sh by its own markers and running it:
#   1. an earlier report is moved aside (not deleted), so the report path is free and the old verdict is kept;
#   2. the moved file no longer matches the pr-*-review.md globs that review-verdict.sh and rework-spawn.sh read;
#   3. a dry run and YMIR_REVIEW_KEEP_REPORT=1 move nothing; a missing report is a no-op;
#   4. the judge brief tells the judge to Read an existing report before writing it.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SPAWN="$ROOT/bin/agents/eindri-review-spawn.sh"
TEMPLATE="$ROOT/.agents/assets/templates/review-brief.template.md"
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=$((fail+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
BLOCK="$T/block.sh"
awk '/^# ── the judge writes its verdict once/{f=1} f; /^# ── end of the set-aside/{f=0}' "$SPAWN" >"$BLOCK"
grep -q 'set_aside_prior_report()' "$BLOCK" && ok "the set-aside block is found by its markers" \
  || bad "the set-aside block is found by its markers" "nothing cut from eindri-review-spawn.sh"

R="$T/state/eindri-reports"; mkdir -p "$R"
REPORT_PATH="$R/pr-o--r-7-review.md"
run() { ( DRY="${1:-0}"; source "$BLOCK" ) 2>&1; }

# ── 1 · an earlier report is set aside ──
printf 'judged-head: abc\nverdict: NEEDS-REWORK\n' >"$REPORT_PATH"
out="$(run 0)"
[ ! -e "$REPORT_PATH" ] && ok "the report path is free for the new judge" || bad "the report path is free for the new judge" "$out"
moved=( "$R"/pr-o--r-7-review.prior-*.md )
[ -f "${moved[0]}" ] && grep -q 'NEEDS-REWORK' "${moved[0]}" && ok "the earlier verdict is kept beside it" \
  || bad "the earlier verdict is kept beside it" "$(ls "$R")"
case "$out" in *"set aside"*) ok "and the spine says where it went" ;; *) bad "and the spine says where it went" "$out" ;; esac

# ── 2 · the kept file is out of the verdict readers' globs ──
n=0; for f in "$R"/pr-*-review.md; do [ -e "$f" ] && n=$((n+1)); done
[ "$n" = 0 ] && ok "pr-*-review.md no longer matches the kept file" || bad "pr-*-review.md no longer matches the kept file" "$(ls "$R")"

# ── 3 · dry run, the keep switch, and no report ──
printf 'x\n' >"$REPORT_PATH"
run 1 >/dev/null
[ -f "$REPORT_PATH" ] && ok "a dry run moves nothing" || bad "a dry run moves nothing"
YMIR_REVIEW_KEEP_REPORT=1 run 0 >/dev/null
[ -f "$REPORT_PATH" ] && ok "YMIR_REVIEW_KEEP_REPORT=1 keeps the report" || bad "YMIR_REVIEW_KEEP_REPORT=1 keeps the report"
rm -f "$R"/*
out="$(run 0)"
[ -z "$(ls -A "$R")" ] && [ -z "$out" ] && ok "with no report there is nothing to do and nothing said" \
  || bad "with no report there is nothing to do and nothing said" "$out"

# ── 4 · the brief ──
grep -q 'already exists, Read it first' "$TEMPLATE" && ok "the judge brief says to Read an existing report first" \
  || bad "the judge brief says to Read an existing report first"

bash -n "$SPAWN" && ok "eindri-review-spawn.sh parses" || bad "eindri-review-spawn.sh parses"
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
