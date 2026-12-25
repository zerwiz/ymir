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
#   4. the judge brief tells the judge to Read an existing report before writing it;
#   5. the spine itself, run from its claim block to its end with stubbed doors: a claim refusal, a model refusal
#      and a failed spawn each leave the earlier report at REPORT_PATH (no judge sat, so nothing is hidden), a dry
#      run moves nothing, and only a seated judge finds the path free (the judge's review of PR #1309, item 2).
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
run() { ( DRY="${1:-0}"; source "$BLOCK"
  _p="$(set_aside_prior_report "$REPORT_PATH")"
  [ -n "$_p" ] && printf 'review-spawn: an earlier report was set aside at %s\n' "$_p" >&2; true ) 2>&1; }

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

# ── 5 · the spine, from the claim to the seat: no judge seated means the report stays ──
TAIL="$T/tail.sh"
awk '/^# ── the claim: one judge per PR head/{f=1} f' "$SPAWN" >"$TAIL"
grep -q 'set_aside_prior_report "$REPORT_PATH"' "$TAIL" && ok "the set-aside is made after the claim block, not before it" \
  || bad "the set-aside is made after the claim block, not before it" "the call is not in the spine's tail"
S="$T/stub/agents"; mkdir -p "$S" "$T/stub/fleet"
cat >"$S/claim.sh" <<'SH'
#!/usr/bin/env bash
case "$1" in take|check) [ "${STUB_CLAIM_RC:-0}" = 0 ] || { echo "claim: pr:o/r#7 is held by seat-x"; exit "$STUB_CLAIM_RC"; } ;; esac
exit 0
SH
cat >"$S/einherjar-spawn.sh" <<'SH'
#!/usr/bin/env bash
printf 'report-at-spawn=%s\n' "$([ -e "$STUB_REPORT" ] && echo present || echo free)" >>"$STUB_LOG"
exit "${STUB_SPAWN_RC:-0}"
SH
printf '#!/usr/bin/env bash\nexit 0\n' >"$S/sender.sh"
cat >"$T/stub/fleet/work.py" <<'PY2'
import os, sys
if os.environ.get("STUB_WORK_RC", "4") != "0":
    print("refused: the judge may not share the worker's family", file=sys.stderr)
    raise SystemExit(int(os.environ.get("STUB_WORK_RC", "4")))
print("--harness pi --model judge-model")
PY2
chmod +x "$S"/*.sh
spine() {  # [VAR=value …] → runs the spine's tail; prints SKIP/EXIT lines
  ( export STUB_REPORT="$REPORT_PATH" STUB_LOG="$T/spawn.log"
    SCRIPT_DIR="$S" _slug="o/r" PR_NUMBER=7 PR_URL=https://example.org/o/r/pull/7 BRANCH=b ID=t1 REVIEW_ID=pr-o--r-7-review HEAD_SHA=abc PROJECT=/nowhere
    SHARED_STATE="$T/state" SHARED_DATA="$T/data" SHARED_ROOT="$T" REVIEWED_DIR="$T/state/.reviewed"
    MARKER="$T/state/.reviewed/t1" HEAD_MARKER="" MERGER="" BRIEF="$T/brief.md"
    BACKEND=herdr HARNESS=pi MODEL=m EFFORT=high NO_TASK=0 TASK_META="$T/meta" DRY="${DRY:-0}"
    mkdir -p "$REVIEWED_DIR"
    meta_value() { printf 'worker-model\n'; }
    release_claim() { :; }
    skip() { printf 'SKIP %s\n' "$*"; exit 0; }
    source "$BLOCK"
    # shellcheck disable=SC1090
    . "$TAIL" ) 2>&1; printf 'EXIT %s\n' "$?"
}
fresh() { rm -f "$R"/*; : >"$T/spawn.log"; printf 'judged-head: old\nverdict: NEEDS-REWORK\n' >"$REPORT_PATH"; }
kept() {  # <label> <out>
  if [ -f "$REPORT_PATH" ] && grep -q NEEDS-REWORK "$REPORT_PATH" && ! ls "$R"/*.prior-*.md >/dev/null 2>&1; then ok "$1"
  else bad "$1" "$2 | $(ls "$R")"; fi
}

fresh; out="$(STUB_CLAIM_RC=1 spine)"
case "$out" in *"SKIP another seat already holds"*) kept "a claim refusal leaves the earlier report at REPORT_PATH" "$out" ;;
  *) bad "a claim refusal leaves the earlier report at REPORT_PATH" "$out" ;; esac
fresh; out="$(STUB_WORK_RC=3 spine)"
case "$out" in *"SKIP the work profile's judge was refused"*) kept "a model refusal leaves the earlier report at REPORT_PATH" "$out" ;;
  *) bad "a model refusal leaves the earlier report at REPORT_PATH" "$out" ;; esac
fresh; out="$(STUB_SPAWN_RC=7 spine)"
case "$out" in *"NO judge is seated"*"EXIT 1"*) kept "a failed spawn puts the earlier report back at REPORT_PATH" "$out" ;;
  *) bad "a failed spawn puts the earlier report back at REPORT_PATH" "$out" ;; esac
fresh; out="$(DRY=1 spine)"
kept "a dry run of the spine moves nothing" "$out"
fresh; out="$(spine)"
if [ ! -e "$REPORT_PATH" ] && grep -q 'report-at-spawn=free' "$T/spawn.log" && ls "$R"/*.prior-*.md >/dev/null 2>&1; then
  ok "a seated judge finds the path free, the earlier verdict kept beside it"
else bad "a seated judge finds the path free, the earlier verdict kept beside it" "$out | $(ls "$R") | $(cat "$T/spawn.log")"; fi

bash -n "$SPAWN" && ok "eindri-review-spawn.sh parses" || bad "eindri-review-spawn.sh parses"
printf '%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
