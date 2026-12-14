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
#   2. the review spine's own claim block, executed against the real claim.sh, adopts a STALE offer only on a
#      second death signal it can see (the holder's record terminal, or unfinished with no seat standing), and
#      stands the seat down for a LIVE one, a standing seat, needs-decision, no record here, or no herdr.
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

# ── 4 · the review spine itself, executed: a stale claim is adopted only on a second death signal ──
# The spine's claim block is cut out of eindri-review-spawn.sh by its own section markers and RUN against the real
# claim.sh in this throwaway home, with skip/release_claim stubbed to report instead of exiting. So a change to the
# logic fails here even when the strings survive. herdr is stubbed as the one witness of a seat, read through the
# real herdr-agents.py; the holder's errand record lives in the throwaway state shelf.
# Why a second signal (the judge, 2026-12-04, on efe612f8b): nothing beats a judge claim, so a claim older than
# CLAIM_STALE_SECONDS belongs to a live judge as often as a dead one — staleness alone must never seat a second judge.
BLOCK="$T/claim-block.sh"
awk '/^# ── the claim: one judge per PR head/{f=1} /^# ── the judge from the work profile/{f=0} f' "$SPAWN" >"$BLOCK"
[ -s "$BLOCK" ] && ok "the spine's claim block is found by its markers" || bad "the spine's claim block is found by its markers" "no block cut from eindri-review-spawn.sh"
STATE="$T/state"; mkdir -p "$STATE" "$T/bin"
SEATS_FILE="$T/seats.json"; printf '[]' >"$SEATS_FILE"; export SEATS_FILE
cat >"$T/bin/herdr" <<'HDR'
#!/usr/bin/env bash
# stub: `herdr agent list` prints the seats this test declares
printf '{"result":{"agents":%s}}\n' "$(cat "$SEATS_FILE")"
HDR
chmod +x "$T/bin/herdr"
stands() { printf '[{"pane_id":"w9:p1","agent_status":"%s","cwd":"/work/repo/.yggdrasil/%s","foreground_cwd":"/work/repo/.yggdrasil/%s"}]' "$2" "$1" "$1" >"$SEATS_FILE"; }
no_seat() { printf '[]' >"$SEATS_FILE"; }
spine() {  # $1 seat · $2 errand · $3 head · $4 PR number — runs the real block; prints its stderr and SKIP/RELEASED/PROCEEDED
  ( SCRIPT_DIR="$ROOT/bin/agents" _slug="house/repo" PR_NUMBER="$4" DRY=0 REVIEW_ID="$2" HEAD_SHA="$3" SHARED_STATE="$STATE"
    export YMIR_SEAT="$1" PATH="$T/bin:$PATH"
    release_claim() { printf 'RELEASED\n'; }
    skip() { printf 'SKIP %s\n' "$*"; exit 0; }
    # shellcheck disable=SC1090
    . "$BLOCK"
    printf 'PROCEEDED key=%s\n' "$PR_CLAIM_KEY" ) 2>&1
}
stale_by() {  # <pr> <errand>: seat-a takes the claim for <errand>, then lets it go stale
  spine seat-a "$2" h1 "$1" >/dev/null; sleep 2
}
adopted() { case "$2" in *"PROCEEDED key=pr:house/repo#$3"*) ok "$1" ;; *) bad "$1" "$2" ;; esac; }
refused() { case "$2" in *"SKIP another seat already holds this PR as judge"*) case "$2" in *PROCEEDED*) bad "$1" "$2" ;; *) ok "$1" ;; esac ;; *) bad "$1" "$2" ;; esac; }

# a free claim is taken; a LIVE one stands the seat down and is never adopted
out="$(spine seat-a judge-a h1 2)"
adopted "the spine takes a free claim and proceeds" "$out" 2
out="$(spine seat-b judge-b h1 2)"
refused "the spine stands down for a LIVE holder" "$out"
case "$out" in *RELEASED*) ok "and releases what it held before skipping" ;; *) bad "and releases what it held before skipping" "$out" ;; esac
case "$out" in *"is dead"*) bad "a LIVE claim is never judged dead" "$out" ;; *) ok "a LIVE claim is never judged dead" ;; esac

# THE CASE THE SAFETY RESTS ON: stale by the clock, but its holder's record reads working and its seat still stands
sleep 2; printf 'working: launched (heartbeat baseline)\n' >"$STATE/judge-a.status"; stands judge-a working
out="$(spine seat-b judge-b h1 2)"
refused "a stale claim whose record reads working and whose seat stands is NOT adopted" "$out"
case "$out" in *"its seat still stands"*) ok "and the spine says the seat stands" ;; *) bad "and the spine says the seat stands" "$out" ;; esac
out="$(YMIR_SEAT=seat-c bash "$CLAIM" show "pr:house/repo#2" --role judge 2>&1)"
case "$out" in *seat-a*) ok "the ledger still names the living holder" ;; *) bad "the ledger still names the living holder" "$out" ;; esac

# a seat standing idle (herdr's done: the turn ended) is still a seat: not adopted
stands judge-a done
out="$(spine seat-b judge-b h1 2)"
refused "a stale claim whose seat stands idle is NOT adopted" "$out"

# needs-decision waits for the Allfather, seat or no seat
printf 'needs-decision: the operator decides\n' >"$STATE/judge-a.status"; no_seat
out="$(spine seat-b judge-b h1 2)"
refused "a stale claim whose record reads needs-decision is NOT adopted" "$out"

# no record on this machine (a holder elsewhere): its death cannot be seen here
rm -f "$STATE/judge-a.status"
out="$(spine seat-b judge-b h1 2)"
refused "a stale claim with no record here is NOT adopted" "$out"
case "$out" in *"cannot be seen here"*) ok "and the spine says why" ;; *) bad "and the spine says why" "$out" ;; esac

# herdr cannot be asked: not proven
printf 'working: launched\n' >"$STATE/judge-a.status"
out="$(YMIR_HERDR_AGENTS="$T/no-such-reader.py" spine seat-b judge-b h1 2)"
refused "a stale claim is NOT adopted when herdr cannot be asked" "$out"

# dead by the record: a terminal record is adopted, and the ledger names the adopter
printf 'done: APPROVE\n' >"$STATE/judge-a.status"; stands judge-a done
out="$(spine seat-b judge-b h1 2)"
adopted "a stale claim whose record is terminal is adopted" "$out" 2
case "$out" in *"adopting it deliberately"*) ok "and the spine says so on its output" ;; *) bad "and the spine says so on its output" "$out" ;; esac
out="$(YMIR_SEAT=seat-c bash "$CLAIM" show "pr:house/repo#2" --role judge 2>&1)"
case "$out" in *seat-b*) ok "the ledger now names the adopting seat" ;; *) bad "the ledger now names the adopting seat" "$out" ;; esac

# died mid-work: the record is unfinished and no seat stands for it
stale_by 3 judge-d; printf 'working: launched\n' >"$STATE/judge-d.status"; no_seat
out="$(spine seat-b judge-e h1 3)"
adopted "a stale claim whose record is unfinished and whose seat is gone is adopted" "$out" 3
case "$out" in *"no seat stands for it"*) ok "and the spine names the death it saw" ;; *) bad "and the spine names the death it saw" "$out" ;; esac

# A JUDGE THAT NEVER SAT (P-0093, P-0106): this seat's claim, no record and no seat, older than the grace
export CLAIM_STALE_SECONDS=7200; no_seat
spine seat-a ghost-review h1 4 >/dev/null
out="$(spine seat-a judge-f h1 4)"
refused "an unseated judge's claim inside the grace is NOT released" "$out"
printf '[]' >"$SEATS_FILE"; stands ghost-review working
out="$(YMIR_JUDGE_CLAIM_GRACE=0 spine seat-a judge-f h1 4)"
refused "a claim with no record whose seat stands is NOT released" "$out"
no_seat
out="$(YMIR_JUDGE_CLAIM_GRACE=0 spine seat-b judge-f h1 4)"
refused "another seat's claim is never released here" "$out"
out="$(YMIR_JUDGE_CLAIM_GRACE=0 spine seat-a judge-f h1 4)"
adopted "a claim whose judge never seated is released and the judge seated" "$out" 4
case "$out" in *"it never sat"*) ok "and the spine says why" ;; *) bad "and the spine says why" "$out" ;; esac
printf 'working: launched\n' >"$STATE/judge-f.status"
out="$(YMIR_JUDGE_CLAIM_GRACE=0 spine seat-a judge-g h1 4)"
refused "a claim whose errand has a record is NOT released" "$out"

# smoke only: the strings the spine is known by are still there
grep -q "is STALE and offered" "$SPAWN" && grep -q -- "--adopt-stale" "$SPAWN" \
  && ok "smoke: the spine still names the stale offer and --adopt-stale" \
  || bad "smoke: the spine still names the stale offer and --adopt-stale" "a string is gone from eindri-review-spawn.sh"

printf 'review-stale-claim: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
