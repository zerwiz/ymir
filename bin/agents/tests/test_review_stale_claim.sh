#!/usr/bin/env bash
# test_review_stale_claim.sh — a dead seat cannot hold a judge.
#
# WHY (measured 2026-12-04). PR #993 had a green whole-tree gate, a green secret scan and a green gitleaks, and sat
# for two hours while the pr-watch raised the same line every ten minutes. The review claim was held by a seat whose
# last heartbeat was 2h02m old and whose machine was offline: claim.sh offered the claim as STALE, and the review
# spine stopped at that offer instead of taking it. So the door that exists to seat a judge refused to seat one,
# politely, forever.
#
# What this proves:
#   1. claim.sh's own semantics are the ones the spine relies on: a STALE claim is refused without --adopt-stale,
#      and taken with it (the old holder recorded);
#   2. the review spine's own claim block, executed against the real claim.sh, adopts a STALE offer and still
#      stands the seat down for a LIVE one.
#
# Everything runs in a throwaway home: no real claim is read, taken or released.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CLAIM="$ROOT/bin/agents/claim.sh"
SPAWN="$ROOT/bin/agents/eindri-review-spawn.sh"
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=$((fail+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/home" CLAIM_NO_SYNC=1 CLAIM_STALE_SECONDS=1
mkdir -p "$YMIR_HOME/state"

claim() { YMIR_SEAT="$1" bash "$CLAIM" take "pr:house/repo#1" --role judge --errand "$2" ${3:-} 2>&1; }

# ── 1 · a fresh claim is held: another seat is refused, and told it is held, not offered ──
out="$(claim seat-a errand-a)"; rc=$?
[ "$rc" = 0 ] && ok "the first seat takes the claim" || bad "the first seat takes the claim" "$out"
out="$(claim seat-b errand-b)"; rc=$?
[ "$rc" = 1 ] && ok "a second seat is refused while the claim is fresh" || bad "a second seat is refused while the claim is fresh" "rc=$rc $out"
case "$out" in *"is held"*) ok "and it is told the claim is held" ;; *) bad "and it is told the claim is held" "$out" ;; esac

# ── 2 · once the holder stops heart-beating, the claim is OFFERED — still not taken ──
sleep 2
out="$(claim seat-b errand-b)"; rc=$?
[ "$rc" = 1 ] && ok "a stale claim is refused without --adopt-stale" || bad "a stale claim is refused without --adopt-stale" "rc=$rc $out"
case "$out" in *"is STALE and offered"*) ok "and it is named STALE and offered" ;; *) bad "and it is named STALE and offered" "$out" ;; esac

# ── 3 · the deliberate adopt takes it, and records the old holder ──
out="$(claim seat-b errand-b --adopt-stale)"; rc=$?
[ "$rc" = 0 ] && ok "a stale claim is taken with --adopt-stale" || bad "a stale claim is taken with --adopt-stale" "rc=$rc $out"
case "$out" in *seat-b*) ok "the claim now names the adopting seat" ;; *) bad "the claim now names the adopting seat" "$out" ;; esac

# ── 4 · the review spine itself, executed: a STALE claim is adopted, a LIVE one stands the seat down ──
# The spine's claim block is cut out of eindri-review-spawn.sh by its own section markers and RUN against the real
# claim.sh in this throwaway home, with skip/release_claim stubbed to report instead of exiting. So a change to the
# logic fails here even when the strings survive.
BLOCK="$T/claim-block.sh"
awk '/^# ── the claim: one judge per PR head/{f=1} /^# ── the judge from the work profile/{f=0} f' "$SPAWN" >"$BLOCK"
[ -s "$BLOCK" ] && ok "the spine's claim block is found by its markers" || bad "the spine's claim block is found by its markers" "no block cut from eindri-review-spawn.sh"
spine() {  # $1 seat · $2 errand · $3 head — runs the real block; prints its stderr and SKIP/RELEASED/PROCEEDED lines
  ( SCRIPT_DIR="$ROOT/bin/agents" _slug="house/repo" PR_NUMBER=2 DRY=0 REVIEW_ID="$2" HEAD_SHA="$3"; export YMIR_SEAT="$1"
    release_claim() { printf 'RELEASED\n'; }
    skip() { printf 'SKIP %s\n' "$*"; exit 0; }
    # shellcheck disable=SC1090
    . "$BLOCK"
    printf 'PROCEEDED key=%s\n' "$PR_CLAIM_KEY" ) 2>&1
}
# one head throughout: a moved head is a new judgement and may be claimed by design
out="$(spine seat-a judge-a h1)"
case "$out" in *"PROCEEDED key=pr:house/repo#2"*) ok "the spine takes a free claim and proceeds" ;; *) bad "the spine takes a free claim and proceeds" "$out" ;; esac
out="$(spine seat-b judge-b h1)"
case "$out" in *"SKIP another seat already holds this PR as judge"*) ok "the spine stands down for a LIVE holder" ;; *) bad "the spine stands down for a LIVE holder" "$out" ;; esac
case "$out" in *RELEASED*) ok "and releases what it held before skipping" ;; *) bad "and releases what it held before skipping" "$out" ;; esac
case "$out" in *adopting*|*PROCEEDED*) bad "a LIVE claim is never adopted" "$out" ;; *) ok "a LIVE claim is never adopted" ;; esac
sleep 2
out="$(spine seat-b judge-b h1)"
case "$out" in *"PROCEEDED key=pr:house/repo#2"*) ok "the spine adopts a STALE claim and proceeds" ;; *) bad "the spine adopts a STALE claim and proceeds" "$out" ;; esac
case "$out" in *"adopting it deliberately"*) ok "and says so on its output" ;; *) bad "and says so on its output" "$out" ;; esac
case "$out" in *SKIP*) bad "a STALE claim does not stand the seat down" "$out" ;; *) ok "a STALE claim does not stand the seat down" ;; esac
out="$(YMIR_SEAT=seat-c bash "$CLAIM" check "pr:house/repo#2" --role judge 2>&1)"
case "$out" in *seat-b*) ok "the ledger now names the adopting seat" ;; *) bad "the ledger now names the adopting seat" "$out" ;; esac

# smoke only: the strings the spine is known by are still there
grep -q "is STALE and offered" "$SPAWN" && grep -q -- "--adopt-stale" "$SPAWN" \
  && ok "smoke: the spine still names the stale offer and --adopt-stale" \
  || bad "smoke: the spine still names the stale offer and --adopt-stale" "a string is gone from eindri-review-spawn.sh"

printf 'review-stale-claim: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
