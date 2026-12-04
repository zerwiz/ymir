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
#   2. the review spine carries the adopt path for a STALE offer and still refuses a LIVE one.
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

# ── 4 · the review spine carries the adopt path, and only for a STALE offer ──
grep -q "is STALE and offered" "$SPAWN" \
  && ok "the spine recognises a stale offer" \
  || bad "the spine recognises a stale offer" "no STALE match in eindri-review-spawn.sh"
grep -q -- "--adopt-stale" "$SPAWN" \
  && ok "the spine adopts it deliberately" \
  || bad "the spine adopts it deliberately" "no --adopt-stale in eindri-review-spawn.sh"
# the live refusal must survive: the skip line is still the fall-through
grep -q 'skip "another seat already holds this PR as judge' "$SPAWN" \
  && ok "a live holder still stands the seat down" \
  || bad "a live holder still stands the seat down" "the skip line is gone"

printf 'review-stale-claim: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
