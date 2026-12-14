#!/usr/bin/env bash
# eindri-wake-lib.sh — the ONE delivery ledger behind the Eindri push path.
#
# Sourced, never executed. Two roads wake Brokk from a finished errand — the
# poller's action half (bin/agents/eindri-acclaim.sh) and the failsafe sweep
# (bin/agents/eindri-handoff.sh). They must read and write the SAME ground:
#
#   the shelf   $STATE/eindri-reports|eindri-questions/<id>.md  ← the contract
#   the ledger  $STATE/eindri-delivered/<id>.<kind>             ← exactly-once
#   the queue   $STATE/.wake-queue                              ← the wake
#
# Before this, the two roads kept private markers ($STATE/eindri-done/ against
# $STATE/eindri-handoff/), so one finished errand could be delivered twice, and
# a worker that wrote only the status shelf was invisible to the sweep. One
# ledger, one wake per (id, kind), whichever road arrives first.
set -u
# Every line the helm reads begins with a Sol stamp (plan 272, fault 4).
_EWL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -r "$_EWL_DIR/../time/sol-lib.sh" ] && . "$_EWL_DIR/../time/sol-lib.sh"
# A tree without the lib (a copied door) still stamps, in the same shape.
command -v sol_line >/dev/null 2>&1 || {
  sol_line() { date '+%Y-%m-%d %H:%M %Z'; }
  sol_is_stamped() { case "${1:-}" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\ [0-9][0-9]:[0-9][0-9]*) return 0 ;; esac; return 1; }
  sol_stamped() { local t="$*"; if sol_is_stamped "$t"; then printf '%s' "$t"; else printf '%s — %s' "$(sol_line)" "$t"; fi; }
}

# The helm's state — where everything FOR THE HELM is written (the wake queue,
# the report and question shelves, the delivery ledger, the status files).
# A worker runs with its own seat dir in BROKK_MACHINE_STATE_DIR and
# BROKK_STATE_OVERRIDE (its private working state). That override must never
# redirect what is for the helm: a wake filed in a seat's queue is a wake nobody
# reads (plan 272, fault 1). Any OTHER override (a test's temp dir, a deliberate
# redirect) is honoured.  Usage: eindri_helm_state <result-var> <default-state>
eindri_helm_state() {
  local _rv=$1 _def=$2 _ov="${BROKK_STATE_OVERRIDE:-}"
  if [ -n "$_ov" ] && [ "$_ov" = "${BROKK_MACHINE_STATE_DIR:-}" ]; then _ov=""; fi
  printf -v "$_rv" '%s' "${BROKK_HELM_STATE:-${_ov:-$_def}}"
}

# Fill EINDRI_STATE from the caller's STATE, or resolve it exactly as every
# other shell tool does (bin/vault/hoard-lib.sh). Idempotent.

# 0 when (id, kind) has already been delivered by EITHER road. The legacy
# markers are honoured so a home that fed the old two-ledger shape never
# re-fires news the operator already saw.
eindri_is_delivered() {  # <id> <kind: report|question>
  local id=$1 kind=$2 d="$EINDRI_STATE"
  [ -f "$d/eindri-delivered/$id.$kind" ] && return 0
  [ -f "$d/eindri-handoff/$id.$kind" ] && return 0
  [ -f "$d/eindri-done/$id.md" ] && return 0
  return 1
}

# The STRICT pair, for the sweeps' own kinds (dead, noperm). `eindri_is_delivered` honours the legacy
# eindri-done marker, which ANY earlier delivery of the same errand writes, so a seat that once sent a question
# or a report could never again be reported dead (seen 2026-12-01..04: a closed worker pane went unnoticed).
# These two read and write the one file of the kind and nothing else.
eindri_kind_delivered() {  # <id> <kind>
  [ -f "$EINDRI_STATE/eindri-delivered/$1.$2" ]
}
eindri_mark_kind() {  # <id> <kind>
  mkdir -p "$EINDRI_STATE/eindri-delivered" 2>/dev/null || true
  printf '%s %s delivered %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" >"$EINDRI_STATE/eindri-delivered/$1.$2"
}

# Record the delivery once, on the shared ledger. The eindri-done marker is
# kept as a compatibility write: the heartbeat and older readers consult it.
eindri_mark_delivered() {  # <id> <kind>
  local id=$1 kind=$2 d="$EINDRI_STATE"
  mkdir -p "$d/eindri-delivered" "$d/eindri-done" 2>/dev/null || true
  printf '%s %s delivered %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$id" "$kind" >"$d/eindri-delivered/$id.$kind"
  printf '%s %s: delivered %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$id" "$kind" >"$d/eindri-done/$id.md"
}

# The durable wake. This is the act the arm only notifies: once it is here,
# a finished errand reaches Brokk with no poller, no sweep, and no arm.
# eindri_queue_wake <line> [class] — the class (plan 328: voice | ask | report) rides as a
# trailing `class=<c>` tab field, so the drain presents a question before a report and both
# after a person's voice. Readers that match from the head of the line are untouched.
eindri_queue_wake() {  # <line> [class]
  local line=$1 wclass=${2:-} d="$EINDRI_STATE"
  mkdir -p "$d" 2>/dev/null || true
  # IDEMPOTENT WHILE IT WAITS (plan 304 phase 4): the same words not yet shown are one wake, not two. The words are
  # the key and the stamp is not. A line the last drain presented (.wake-drained) does not count: the coming ack
  # removes it, so a same-words wake filed between the drain and the ack must be queued or it is lost.
  local shown="$d/.wake-drained"
  [ -r "$shown" ] || shown=/dev/null
  if [ -r "$d/.wake-queue" ] && W="$line" awk -F'\t' '{ t=$1; sub(/^[0-9-]+ [0-9:]+( [A-Za-z0-9+-]+)? — /, "", t) }
       t == ENVIRON["W"] { n += (FILENAME == ARGV[1]) ? 1 : -1 } END { exit !(n > 0) }' "$d/.wake-queue" "$shown"; then return 0; fi
  if command -v sol_stamped >/dev/null 2>&1; then line="$(sol_stamped "$line")"; fi
  case "$wclass" in voice|ask|report) line="$line"$'\t'"class=$wclass" ;; esac
  printf '%s\n' "$line" >>"$d/.wake-queue"
}
