#!/usr/bin/env bash
# eindri-handoff.sh — the handoff failsafe. An Eindri's work ALWAYS reaches Brokk.
#
# The fast road is the when-adapter (eindri-seen.sh → eindri-acclaim.sh, driven
# by .agents/backend/fm-procevent.sh). It is good, and it can fail four ways we
# have actually seen:
#
#   1. the poller is not running           → nothing fires, ever
#   2. the arm wrote its spec into a
#      worktree instead of the hoard       → written, then deleted
#   3. nobody looked                       → the report sat on the shelf
#   4. the worker wrote the wrong shelf    → the status line was not swept
#
# A handoff that depends on one poller alive is not a handoff. This is the SLOW
# road that cannot be missed: it sweeps the report and question shelves for
# anything NOT yet delivered to Brokk and puts it in the wake queue, so Sága's
# drain surfaces it in the very next session digest. It is idempotent — the ONE
# shared delivery ledger (bin/agents/eindri-wake-lib.sh) marks each item, so a second
# sweep never re-fires old news and the poller's acclaim never doubles a wake.
#
#   eindri-handoff.sh sweep     # deliver everything undelivered (the failsafe)
#   eindri-handoff.sh status    # what is waiting, without delivering
#
# Exit: 0 nothing waited (or all delivered), 3 something WAS waiting and is now
# delivered, 1 error, 2 usage. `3` means "there was a miss, and it is fixed".
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../../vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
fi
hoard_state_dir YMIR_STATE_DIR
. "$SCRIPT_DIR/eindri-wake-lib.sh"
eindri_helm_state STATE "$YMIR_STATE_DIR"

EINDRI_STATE="$STATE"
QUEUE="$STATE/.wake-queue"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
ACTION="${1:-sweep}"; shift || true

mkdir -p "$STATE/eindri-reports" "$STATE/eindri-questions" "$STATE/eindri-delivered" 2>/dev/null || true

# The shelf an item sits on, its name, and the kind the wake should carry.
# A question needs an ANSWER; a report needs a REVIEW. They never share a marker.
# ── the third shelf: a seat that FINISHED but never said so ───────────────────
#
# The fast road needs the worker to call `eindri-acclaim.sh` as its terminal act.
# Measured 2026-11-05: an errand committed its work and stopped; its `.status` still
# read "working: launched …" and the pane said `done`. Nothing raised a line — the
# arm was healthy, the worker simply never spoke. This detects that state from the
# two facts that are always true instead of from the one that must be remembered:
# the pane's own status, and commits in the worktree.
# THE SWEEP IS CHEAP (2026-12-03). It runs every arm cycle (5 s), and it was the box's fork storm: ~870
# processes a second, about one core, all day. Two faults: (1) a seat was "marked done" with
# `sed s/^seat_state=.*/…/`, which does nothing when the meta has no seat_state line — 100 old metas never
# were, so each was re-examined every cycle forever; (2) every such seat ran its own `herdr agent list |
# python3` and a sed per key. Now the mark appends the line when it is missing, herdr is asked ONCE per
# sweep, and a meta is read by the shell itself (no sed, no basename, no subshell per key).
meta_get() {  # <meta> <key>… — the first key that has a value (read by the shell, no fork)
  local meta=$1 line k; shift
  for k in "$@"; do
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in "$k="*) printf '%s' "${line#*=}"; return 0 ;; esac
    done <"$meta"
  done
  return 0
}

mark_seat_done() {  # <meta> — seat_state=done and state=done, added when the line is missing
  local meta=$1 k
  for k in seat_state state; do
    if grep -q "^$k=" "$meta" 2>/dev/null; then
      sed -i "s/^$k=.*/$k=done/" "$meta" 2>/dev/null || true
    else
      printf '%s=done\n' "$k" >>"$meta" 2>/dev/null || true
    fi
  done
}

# The idle grace of the silent-finish detector: a stamp per seat, written at the first idle sample and removed
# by any working sample, so the grace is continuous, never one glance. The seat's own status record speaks too:
# a record written inside the grace is a worker that is still talking.
SILENT_GRACE="${EINDRI_SILENT_GRACE:-1800}"
case "$SILENT_GRACE" in ''|*[!0-9]*) SILENT_GRACE=1800 ;; esac
IDLE_DIR="$STATE/.handoff-idle"

idle_age() {  # <id> -> 0 when the seat has been idle (and its record quiet) for the whole grace
  local id=$1 now since="" st_m
  now="$(date +%s)"
  if [ -r "$IDLE_DIR/$id" ]; then read -r since <"$IDLE_DIR/$id" 2>/dev/null || since=""; fi
  case "$since" in ''|*[!0-9]*)
    mkdir -p "$IDLE_DIR" 2>/dev/null; printf '%s\n' "$now" >"$IDLE_DIR/$id" 2>/dev/null
    return 1 ;;
  esac
  # A stamp older than the seat's own meta belongs to an EARLIER seat under the same id (review ids repeat per PR):
  # a re-seated worker starts its grace afresh, never inherits the last one's idle time (#1274 judge, item 1).
  if [ -f "$STATE/$id.meta" ]; then
    local m_m; m_m="$(stat -c %Y "$STATE/$id.meta" 2>/dev/null || stat -f %m "$STATE/$id.meta" 2>/dev/null || echo 0)"
    if [ "$since" -lt "$m_m" ]; then printf '%s\n' "$now" >"$IDLE_DIR/$id" 2>/dev/null; return 1; fi
  fi
  [ $(( now - since )) -ge "$SILENT_GRACE" ] || return 1
  if [ -f "$STATE/$id.status" ]; then
    st_m="$(stat -c %Y "$STATE/$id.status" 2>/dev/null || stat -f %m "$STATE/$id.status" 2>/dev/null || echo 0)"
    [ $(( now - st_m )) -ge "$SILENT_GRACE" ] || return 1
  fi
  return 0
}

finished_silently() {  # prints "<id>	<commits>	<pane>" for each silent finish
  local st id meta wt pane commits panes=""
  command -v herdr >/dev/null 2>&1 || return 0
  for meta in "$STATE"/*.meta; do
    [ -f "$meta" ] || continue
    id="${meta##*/}"; id="${id%.meta}"
    # the meta carries `seat_state` (unknown|working|done|failed) and `window` (the pane),
    # NOT `state`/`pane` — a detector reading the wrong keys finds nothing and says nothing
    st="$(meta_get "$meta" seat_state)"
    case "$st" in done|failed|needs-decision) rm -f "$IDLE_DIR/$id" 2>/dev/null; continue ;; esac   # a settled seat leaves no stamp
    wt="$(meta_get "$meta" worktree)"
    [ -n "$wt" ] && [ -d "$wt" ] || continue
    pane="$(meta_get "$meta" window pane)"
    [ -n "$pane" ] || continue
    # the pane's own word: an agent that is gone or done, not one still working. herdr is asked once per sweep.
    if [ -z "$panes" ]; then
      panes="$(herdr agent list 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: raise SystemExit(0)
for a in (d.get("result") or {}).get("agents") or []:
    print("%s\t%s" % (a.get("pane_id") or "", a.get("agent_status") or ""))
' 2>/dev/null)"
      [ -n "$panes" ] || panes=$'\t'
    fi
    pane_status=""
    while IFS=$'\t' read -r _p _s; do [ "$_p" = "$pane" ] && { pane_status="$_s"; break; }; done <<<"$panes"
    case "$pane_status" in
      done|idle|"") ;;
      *) [ -e "$IDLE_DIR/$id" ] && rm -f "$IDLE_DIR/$id" 2>/dev/null   # a working sample resets the grace
         continue ;;
    esac
    # ONE IDLE SAMPLE IS NOT A FINISH (2026-12-14, problem P-0034). Claude Code reads `idle` right after it is
    # seated, between turns, while it waits on a background task or on the governor. The sweep filed every such
    # sample as "finished without a terminal word", and the tab reaper then closed the seat on that stub: five
    # live workers in a row on one machine. An idle pane now counts only after it has stayed idle, sample after
    # sample, for the grace (EINDRI_SILENT_GRACE, default 1800 s), and its status record has not moved inside it.
    if [ "$pane_status" = idle ] && [ "$SILENT_GRACE" -gt 0 ]; then
      idle_age "$id" || continue
    fi
    commits="$(git -C "$wt" rev-list --count origin/main..HEAD 2>/dev/null || echo 0)"
    printf '%s\t%s\t%s\t%s\n' "$id" "$commits" "$pane" "$pane_status"
  done
}

waiting_items() {
  local f name
  for f in "$STATE/eindri-questions"/*.md; do
    [ -f "$f" ] || continue
    name="${f##*/}"; name="${name%.md}"
    eindri_is_delivered "$name" question && continue
    printf 'QUESTION\t%s\t%s\n' "$name" "$f"
  done
  for f in "$STATE/eindri-reports"/*.md; do
    [ -f "$f" ] || continue
    name="${f##*/}"; name="${name%.md}"
    eindri_is_delivered "$name" report && continue
    printf 'REPORT\t%s\t%s\n' "$name" "$f"
  done
}

count_waiting() { waiting_items | grep -c . || true; }

deliver() {  # <kind> <name> <path>
  local kind=$1 name=$2 path=$3 wake_kind line
  local wclass=report
  case "$kind" in
    QUESTION) wake_kind=question; wclass=ask
              line="eindri $name QUESTION: $path — answer with bin/agents/eindri-answer.sh $name \"…\" (handoff failsafe)" ;;
    *)        wake_kind=report
              if grep -q '^swept: ' "$path" 2>/dev/null; then
                # the sweep's own guess: the worker said nothing. The helm is woken to look; the seat stays open.
                line="eindri $name went silent: no terminal word, idle past the grace — the sweep's note at $path; the seat is left open, look at it (handoff failsafe)"
              else
                line="eindri $name reported: report filed at $path (handoff failsafe)"
              fi ;;
  esac
  eindri_queue_wake "$line" "$wclass"
  eindri_mark_delivered "$name" "$wake_kind"
  if [ -x "$SCRIPT_DIR/../../systems/snotra/services/tts-lease/ymir-say.sh" ]; then
    [ "$kind" = "QUESTION" ] && "$SCRIPT_DIR/../../systems/snotra/services/tts-lease/ymir-say.sh" alarm "Eindri $name asks — answer it" >/dev/null 2>&1 \
                            || "$SCRIPT_DIR/../../systems/snotra/services/tts-lease/ymir-say.sh" note "Eindri $name reported" >/dev/null 2>&1
  fi
}

case "$ACTION" in
  status)
    n="$(count_waiting)"
    printf 'eindri-handoff[1]{action,waiting,state}:\n  "status",%s,"%s"\n' \
      "$n" "$([ "$n" -gt 0 ] && echo 'undelivered work on the shelf' || echo 'nothing waiting')"
    waiting_items | while IFS=$'\t' read -r k a p; do printf '  "%s","%s","%s"\n' "$k" "$a" "$p"; done
    [ "$n" -gt 0 ] && exit 3
    exit 0 ;;

  sweep|"")
    delivered=0
    dead_seats=0
    seal_ready=0
    # The SECOND question comes first: before delivering what the shelves hold,
    # cross-check every live claim against its pane. A seat whose pane holds a
    # shell has no report to deliver and never will, and its status says
    # `working` — the fault plan 189 §18 measured for a whole day. This door
    # corrects the record and hands the word to Gná (bin/agents/eindri-liveness.sh),
    # so the sweep wakes the seat about the silence as well as about the news.
    # A seat that finished and never said so: file its report from the two facts that
    # are always true (the pane's status and its commits), then let the shelf deliver it.
    while IFS=$'\t' read -r sid scommits spane sstate; do
      [ -n "$sid" ] || continue
      report="$STATE/eindri-reports/$sid.md"
      # A REVIEW seat owes a verdict (plan 272, fault 6). One went idle with nothing and was filed as any silent
      # worker: "finished without a terminal word", 0 commits — which says nothing the helm can act on. A review ends
      # in a verdict or says WHY it has none: the sweep looks for the verdict the seat left (a REVIEW.md / REPORT.md in
      # its worktree, a verdict line in its status) and files THAT; if there is none it files an explicit "no verdict",
      # with the reasons it can see and the one command that seats the review again.
      _mode="$(meta_get "$STATE/$sid.meta" mode)"
      _wtree="$(meta_get "$STATE/$sid.meta" worktree)"
      case "$_mode:$sid" in
        review:*|*:*-review)
          if [ ! -f "$report" ]; then
            _verdict=""; _from=""
            for _vf in "$_wtree/REVIEW.md" "$_wtree/REPORT.md" "$_wtree/review.md"; do
              [ -f "$_vf" ] || continue
              _verdict="$(grep -m1 -iE '(APPROVED|NEEDS-REWORK|NEEDS REWORK|REJECTED|BLOCKED)' "$_vf" 2>/dev/null || true)"
              [ -n "$_verdict" ] && { _from="$_vf"; break; }
            done
            [ -n "$_verdict" ] || { _verdict="$(grep -iE '^[a-z-]+: .*(APPROVED|NEEDS-REWORK|NEEDS REWORK|REJECTED)' "$STATE/$sid.status" 2>/dev/null | tail -1)"; [ -n "$_verdict" ] && _from="$STATE/$sid.status"; }
            if [ -n "$_verdict" ]; then
              {
                printf '# %s — review verdict recovered\n\n' "$sid"
                printf '%s\n\n' "$_verdict"
                printf -- '- the seat went idle without running eindri-acclaim.sh; its verdict was read from %s\n' "$_from"
              } >"$report" 2>/dev/null || continue
            else
              {
                printf '# %s — REVIEW ENDED WITHOUT A VERDICT\n\n' "$sid"
                printf 'swept: eindri-handoff sweep — not the worker'"'"'s report\n\n'
                printf 'no verdict: the review seat went idle and left neither a verdict line nor a REVIEW.md / REPORT.md.\n\n'
                printf -- '- pane: %s (agent status: %s)\n' "$spane" "$sstate"
                printf -- '- commits ahead of origin/main: %s (a reviewer commits nothing; this is not the cause)\n' "$scommits"
                printf -- '- last status line: %s\n' "$(tail -n1 "$STATE/$sid.status" 2>/dev/null || echo none)"
                printf -- '- what to do: seat the review again — bin/agents/eindri-review-spawn.sh (the PR is unjudged)\n'
                printf -- '- detected by: eindri-handoff.sh sweep\n'
              } >"$report" 2>/dev/null || continue
            fi
          fi
          mark_seat_done "$STATE/$sid.meta"
          rm -f "$IDLE_DIR/$sid" 2>/dev/null   # a review settled with no verdict leaves no stamp for the next seat of this id
          continue ;;
      esac
      if [ ! -f "$report" ]; then
        {
          printf '# %s — finished without a terminal word\n\n' "$sid"
          # The mark the audit reads: this file is the SWEEP's guess, never the worker's report, and a seat is
          # never closed on it (bin/seat/seat-audit.sh report_for skips a `swept:` file).
          printf 'swept: eindri-handoff sweep — not the worker'"'"'s report\n\n'
          printf -- '- pane: %s (agent status: %s)\n' "$spane" "$sstate"
          printf -- '- commits ahead of origin/main: %s\n' "$scommits"
          printf -- '- detected by: eindri-handoff.sh sweep (the arm cycle)\n'
          printf -- '- the worker never ran eindri-acclaim.sh, so the status still read working\n'
        } >"$report" 2>/dev/null || continue
      fi
      mark_seat_done "$STATE/$sid.meta"
      [ -e "$IDLE_DIR/$sid" ] && rm -f "$IDLE_DIR/$sid" 2>/dev/null
    done < <(finished_silently)

    # The SECOND and THIRD questions are slow (liveness reads every pane, the seal
    # asks GitHub) and their answers change in minutes, not seconds. Measured
    # 2026-12-06 on two dev boxes: asked on every 5 s arm cycle they cost ~2 s and
    # hundreds of forks each time, 1,300-2,700 new processes a second and over a
    # core, all day. They now run at most once per EINDRI_SLOW_SWEEP_SECONDS
    # (default 60; 0 = every sweep); the shelf scan above stays on every cycle.
    slow_due=1
    slow_every="${EINDRI_SLOW_SWEEP_SECONDS:-60}"
    case "$slow_every" in ''|*[!0-9]*) slow_every=60 ;; esac
    slow_stamp="$STATE/.handoff-slow.stamp"
    if [ "$slow_every" -gt 0 ] && [ -f "$slow_stamp" ]; then
      slow_last="$(cat "$slow_stamp" 2>/dev/null)"
      case "$slow_last" in ''|*[!0-9]*) slow_last=0 ;; esac
      [ $(( $(date +%s) - slow_last )) -lt "$slow_every" ] && slow_due=0
    fi
    [ "$slow_due" = 1 ] && date +%s >"$slow_stamp" 2>/dev/null
    if [ "$slow_due" = 1 ] && [ -x "$SCRIPT_DIR/eindri-liveness.sh" ]; then
      liveness_out="$("$SCRIPT_DIR/eindri-liveness.sh" sweep 2>&1)"
      liveness_rc=$?
      [ -n "$liveness_out" ] && printf '%s\n' "$liveness_out"
      [ "$liveness_rc" = 3 ] && dead_seats=$((dead_seats + 1))
    fi
    # The THIRD question: is a PR of this seat ready to be sealed? The seal itself
    # is the seat's act (bin/agents/pr-seal.sh seal <n>), never the sweep's — but
    # the arm's road must be walked every sweep, or the word that a PR is green
    # waits for a human to run a command he does not know about.
    if [ "$slow_due" = 1 ] && [ -x "$SCRIPT_DIR/pr-seal.sh" ]; then
      seal_out="$("$SCRIPT_DIR/pr-seal.sh" watch --quiet 2>&1)"
      seal_rc=$?
      [ -n "$seal_out" ] && printf '%s\n' "$seal_out"
      [ "$seal_rc" = 3 ] && seal_ready=1
    fi
    # Collect first, then deliver — a marker written mid-iteration would shift
    # the glob under us.
    while IFS=$'\t' read -r kind name path; do
      [ -n "${kind:-}" ] || continue
      deliver "$kind" "$name" "$path"
      delivered=$((delivered + 1))
    done < <(waiting_items)

    printf 'eindri-handoff[2]{action,delivered,dead,state}:\n  "sweep",%s,%s,"%s"\n' \
      "$delivered" "$dead_seats" \
      "$([ "$delivered" -gt 0 ] && echo 'undelivered work was waiting — now in the wake queue' || echo 'nothing was waiting')"
    [ "$delivered" -gt 0 ] && exit 3
    [ "$dead_seats" -gt 0 ] && exit 3
    [ "$seal_ready" = 1 ] && exit 3
    exit 0 ;;

  *)
    printf 'error: unknown action %s (sweep|status)\n' "$ACTION" >&2; exit 2 ;;
esac
