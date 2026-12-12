#!/usr/bin/env bash
# test_review_verdict_names.sh — review-verdict.sh reads both names its writers use (2026-12-12):
# the review spine's pr-<owner>--<repo>-<n>-review.md and the bare pr-<n>-review.md. On a fixture state dir.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOOR="$HERE/../review-verdict.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_STATE_DIR="$T/state"; R="$T/state/eindri-reports"; mkdir -p "$R"
pass=0; fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s — %s\n' "$1" "$2"; }

printf 'APPROVE spine ymir 999\n' > "$R/pr-zerwiz--ymir-999-review.md"
printf 'NEEDS-REWORK spine growthagent 88\n' > "$R/pr-zerwiz--growthagent-88-review.md"
printf 'PASS bare 860\n' > "$R/pr-860-review.md"
printf 'APPROVE spine homepage 121\n' > "$R/pr-zerwiz--ymir-homepage-121-review.md"
printf 'REFUSE spine gimle 121\n' > "$R/pr-zerwiz--gimle-121-review.md"

out="$(bash "$DOOR" show 999 2>&1)"
[ "$out" = "APPROVE spine ymir 999" ] && ok "show <n> finds the one spine file for that number" || bad "spine alone" "$out"
out="$(bash "$DOOR" show 88 --repo zerwiz/GrowthAgent 2>&1)"
[ "$out" = "NEEDS-REWORK spine growthagent 88" ] && ok "show --repo reads the spine's lower-cased name" || bad "--repo" "$out"
out="$(bash "$DOOR" show 860 2>&1)"
[ "$out" = "PASS bare 860" ] && ok "the bare name still answers" || bad "bare" "$out"
out="$(bash "$DOOR" show 860 --repo zerwiz/ymir 2>&1)"
[ "$out" = "PASS bare 860" ] && ok "--repo falls back to the bare name" || bad "fallback" "$out"
out="$(bash "$DOOR" show 121 2>&1)"; rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q "2 repositories" && ok "two repositories with #121 refuse and name both" || bad "ambiguous" "rc=$rc $out"
out="$(bash "$DOOR" show 121 --repo zerwiz/ymir-homepage 2>&1)"
[ "$out" = "APPROVE spine homepage 121" ] && ok "--repo settles the ambiguity" || bad "settle" "$out"
out="$(bash "$DOOR" show 9 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "#9 never answers with #999's verdict" || bad "prefix" "rc=$rc $out"
out="$(bash "$DOOR" list 2>&1)"
printf '%s' "$out" | grep -q '"999","zerwiz/ymir",' && printf '%s' "$out" | grep -q '"860","",' && \
  printf '%s' "$out" | grep -q '"121","zerwiz/ymir-homepage",' && ok "list shows both names, with the repository" || bad "list" "$out"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
