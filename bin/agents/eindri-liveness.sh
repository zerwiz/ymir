#!/usr/bin/env bash
# eindri-liveness.sh — the sweep's second question: is the pane still a worker?
#
# `state/<id>.status` is a CLAIM. The pane is the EVIDENCE (plan 189 §18, plan 190
# §4.2). On 2026-11-05 three errands read `working` for most of a day while their
# panes held a shell or a crash: weaver-hook-and-ci at 26 h, telegram-fleet-shape
# and catalogue-the-doors-review with an empty prompt. Nothing compared the claim
# to the pane, so the fleet looked busy and was not.
#
# This door asks the question for every seat this machine launched:
#
#   a pane whose AGENT IS GONE, has EXITED with no terminal line, or CRASHED is DEAD
#   a Claude session restored WITHOUT its seat permissions (`claude --resume` alone, after a reboot) is NOPERM:
#   alive, and refused every tool — the sweep wakes the helm, and bin/agents/eindri-revive.sh restarts it
#
# and, at `sweep`, it CORRECTS the record — appending `failed: … pane <id> …` with
# the evidence — and hands the word to **Gná**, whose arm carries it to the seat
# (the one delivery ledger in bin/agents/eindri-wake-lib.sh, exactly once per seat).
# It is the ear Gná was missing: her first job is not to carry words but to notice
# that there are none.
#
# THE SIBLING QUESTION (2026-11-20). This door answers "is an AGENT here?"; it cannot answer
# "is the WORK moving?" — and two errands that sat 8h45m and 1h50m on one command were both
# judged ALIVE here. That second question is `bin/agents/eindri-stall.sh` (frozen 20 minutes,
# or one command past its limit → wake the helm, steer the worker, then Rödd tells the
# operator). A pane can be alive and frozen at once; the two doors are read together.
#
# Usage:
#   eindri-liveness.sh check [<id> …]   judge only — prints rows, changes nothing
#   eindri-liveness.sh sweep [<id> …]   judge AND correct a DEAD seat's record
#   eindri-liveness.sh list             the seats this machine launched
#   eindri-liveness.sh archive [--days N] [--dry-run] [--restore <id>]
#                                       move closed records older than N days (14) out of the state dir
#
# Exit: 0 every judged seat is alive · 3 a DEAD seat was found · 1 error · 2 usage.
#
# What it will NOT do:
#   · judge a seat whose status is already terminal (done/failed/needs-decision)
#     — a closed claim is not a claim of life;
#   · call a seat DEAD on a machine where the pane cannot be read at all
#     (no herdr, no tmux): that is UNKNOWN, printed with its reason, never a
#     false green and never a false alarm (RULES/25).
set -u
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/hoard-lib.sh" "$SCRIPT_DIR/../../bin/vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
hoard_state_dir YMIR_STATE_DIR
# The seat RECORDS are the HOUSE's, so they resolve from the hoard and never from
# the harness's own machine-state: a worker inherits BROKK_STATE_OVERRIDE pointing
# at ${XDG_STATE_HOME:-~/.local/state}/ymir/seats/<id>, which is pi's continuity
# dir — it holds no meta and no status, and honouring it here would make every
# sweep a silent no-op inside exactly the session that runs it.
STATE="$YMIR_STATE_DIR"
AGENTS_READER="$SCRIPT_DIR/../seat/herdr-agents.py"

. "$SCRIPT_DIR/eindri-wake-lib.sh"
EINDRI_STATE="$STATE"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
ACTION="${1:-check}"; shift || true


meta_field() {  # <file> <key> — one `key=value` line from a meta record
  sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1
}

last_status() {  # <id> — the seat's last claim, verbatim
  tail -n1 "$STATE/$1.status" 2>/dev/null || true
}

# How long the seat has stood. `launched` is the epoch the launch wrote into the
# meta, so this needs nothing beyond a subtraction.
seat_age_s() {  # <id> — seconds since launch; empty when the meta carries no epoch
  local launched
  launched="$(meta_field "$STATE/$1.meta" launched)"
  case "$launched" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s' "$(( $(date +%s) - launched ))"
}

# A DEAD verdict — unless the seat is still settling.
#
# Why this exists (2026-11-06): an errand launched at 23:10:11Z was judged dead at
# 23:14:10Z, 3m59s later, because herdr reported its agent `done` — and `done`
# means *idle between turns*, not *finished*. The agent was mid-errand, working,
# and the false verdict then cost the record its correction: the sweep had already
# spent the once-only `dead` mark, so the worker's own terminal word could not heal
# the report or raise a wake. A quiet pane is evidence of quiet; only distance from
# the launch makes it evidence of death. Inside the grace the verdict is SETTLING,
# which is not DEAD: it corrects nothing and wakes nobody.
verdict_dead() {  # <id> <evidence>
  local id=$1 ev=$2 grace age
  grace="${YMIR_LIVENESS_GRACE_MIN:-10}"
  case "$grace" in ''|*[!0-9]*) grace=10 ;; esac
  if age="$(seat_age_s "$id")" && [ "$age" -ge 0 ] && [ "$age" -lt $((grace * 60)) ]; then
    printf 'SETTLING\t%s — the seat is %ss old, inside the %s min grace\n' "$ev" "$age" "$grace"
    return 0
  fi
  printf 'DEAD\t%s\n' "$ev"
}

# A CLOSED record is not a claim of life (2026-12-05). The sweep walked every record the
# arm ever wrote, ~410 here, and judged the 409 closed ones one by one: ~10 forks each, 4,000
# a pass, which the process-storm ward read as 2,000 new processes a second. A record is closed
# when its last status line is a terminal claim, and `unproven` stays judged: an act that ended
# without its proof is still watched. The test below forks nothing: it reads the status file
# with bash itself.
#
# THE TERMINAL WORDS, IN ONE PLACE (2026-12-12). Four readers ask this set — closed_claim(),
# judge(), correct() and the archive — and each used to write the list out for itself. Adding
# `false-done` to two of them left the other two behind, and the judge on PR #1120 caught it:
# `check <id>` still judged a false-done seat DEAD, and the archive began moving records it had
# always kept. So the words are named once, here, and every reader asks.
#   terminal  — the last status line is a verdict; nothing is left to watch. `resolved` is here
#               because the arm already treats it as ended (ERRAND_ENDED_PREFIXES in watch.py); a word
#               the arm knows and the sweep does not is how a corrected record gets re-opened
#               (measured 2026-12-12: a `resolved:` line was followed by a fresh `failed:` within a minute)
#   standing  — a verdict a sweep may never overwrite: the worker's own word, or the arm's correction
#               (`failed` is left out on purpose: that word is the sweep's own inference)
#   owed      — terminal, and still owed to a person (an answer, a rework); never archived
terminal_claim() {  # <claim>
  case "${1%%:*}" in done|resolved|failed|needs-decision|paused|false-done) return 0 ;; esac
  return 1
}
standing_claim() {  # <claim>
  case "${1%%:*}" in done|resolved|needs-decision|paused|false-done) return 0 ;; esac
  return 1
}
owed_claim() {  # <claim>
  case "${1%%:*}" in needs-decision|paused|false-done) return 0 ;; esac
  return 1
}
# A CLAIM is `<word>: ...` - the state line a seat is asked to write. A stamp line or a report table
# claims nothing, and a record that claims nothing is not judged for life: the queue-warden writes its
# report as a table every ten minutes, and reading that table as a claim made the sweep call it dead on
# every cycle (measured 2026-12-13).
CLAIM_WORDS="working blocked unproven done resolved failed needs-decision paused false-done stopped"
claim_line() {  # <status line>
  local word="${1%%:*}"
  case " $CLAIM_WORDS " in *" $word "*) [ "$word" != "$1" ] && return 0 ;; esac
  return 1
}

closed_claim() {  # <id> — exit 0 when the seat's last status line is terminal (no fork)
  local f="$STATE/$1.status" last="" line
  [ -f "$f" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do [ -n "$line" ] && last=$line; done <"$f"
  [ -n "$last" ] || return 1
  terminal_claim "$last"
}

seats() {  # every LIVE id with a meta record, or the ones the caller named
  local f id
  if [ $# -gt 0 ]; then printf '%s\n' "$@"; return 0; fi
  for f in "$STATE"/*.meta; do
    [ -f "$f" ] || continue
    id=${f##*/}; id=${id%.meta}
    if closed_claim "$id" || ! has_claim "$id"; then continue; fi
    printf '%s\n' "$id"
  done
}
has_claim() {  # <id> — exit 0 when the last status line is a claim: a record that claims nothing is left alone
  local f="$STATE/$1.status" last="" line
  [ -f "$f" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do [ -n "$line" ] && last=$line; done <"$f"
  [ -n "$last" ] || return 1
  claim_line "$last"
}

# How many records the sweep leaves alone because they are closed. Printed in the header so
# a reader can see the sweep is narrow on purpose and not blind.
count_closed() {
  local f id n=0
  for f in "$STATE"/*.meta; do
    [ -f "$f" ] || continue
    id=${f##*/}; id=${id%.meta}
    if closed_claim "$id" || ! has_claim "$id"; then n=$((n + 1)); fi
  done
  printf '%s' "$n"
}

# --- the pane, read through the ONE door ------------------------------------
# herdr: bin/seat/herdr-agents.py (agents, not panes — a pane is not an agent);
# tmux: the pane's own foreground command.
herdr_agent() {  # <pane> <worktree> -> "pane\tstate\tcwd" when an agent stands there
  [ -r "$AGENTS_READER" ] || return 1
  command -v herdr >/dev/null 2>&1 || return 1
  python3 "$AGENTS_READER" --find --pane "$1" 2>/dev/null && return 0
  if [ -n "$2" ]; then python3 "$AGENTS_READER" --find --cwd "$2" 2>/dev/null && return 0; fi
  return 1
}

herdr_pane_exists() {  # <pane> — 0 when herdr still lists the pane at all
  command -v herdr >/dev/null 2>&1 || return 1
  herdr pane list 2>/dev/null | grep -q "\"pane_id\"[[:space:]]*:[[:space:]]*\"$1\""
}

tmux_window() {  # <window-id> -> the pane foreground commands in that window
  command -v tmux >/dev/null 2>&1 || return 1
  tmux list-panes -a -F '#{window_id} #{pane_current_command}' 2>/dev/null \
    | awk -v w="$1" '$1==w {print $2}'
}

# The verdict for one seat: ALIVE · DEAD · UNKNOWN · SKIP, with its evidence.
judge() {  # <id> -> "verdict\tevidence"
  local id=$1 claim backend pane wt hit state cmd
  claim="$(last_status "$id")"
  if [ -z "$claim" ]; then printf 'SKIP\tno status line — nothing claims life\n'; return 0; fi
  if terminal_claim "$claim"; then
    printf 'SKIP\tstatus is already terminal: %.60s\n' "$claim"; return 0
  fi
  # THE NAMED-ID ROAD ASKS THE SAME QUESTION (2026-12-13). seats() passes named ids through
  # unfiltered, so a caller that names one by hand (check <id>) skipped has_claim() and judged a
  # report table as a seat — the queue-warden was still corrected once per cycle this way after the
  # table rule landed.
  if ! claim_line "$claim"; then
    printf 'SKIP\tnot a claim: %.60s\n' "$claim"; return 0
  fi
  backend="$(meta_field "$STATE/$id.meta" backend)"
  pane="$(meta_field "$STATE/$id.meta" window)"
  wt="$(meta_field "$STATE/$id.meta" worktree)"

  # A Smiðja seat holds no agent in its pane (plan 315): its runner is the worker, and the runner's pid is the evidence.
  if [ "$(meta_field "$STATE/$id.meta" road)" = factory ]; then
    cmd="$(head -1 "$STATE/$id.factory.started" 2>/dev/null)"
    if [ -n "$cmd" ] && kill -0 "$cmd" 2>/dev/null; then
      printf 'ALIVE\tthe factory runner is pid %s (%s)\n' "$cmd" "$claim"
    else
      verdict_dead "$id" "the factory runner (pid ${cmd:-unknown}) is gone and filed no terminal line"
    fi
    return 0
  fi

  if [ "$backend" = tmux ]; then
    cmd="$(tmux_window "$pane")"
    if [ -z "$cmd" ]; then
      printf 'UNKNOWN\ttmux is not running or window %s is unreadable on this machine\n' "$pane"; return 0
    fi
    case "$cmd" in
      *bash|*zsh|*sh|*fish|*nu)
        verdict_dead "$id" "the pane holds a shell ($(printf '%s' "$cmd" | head -1)), not an agent"; return 0 ;;
      *)
        printf 'ALIVE\tthe pane is running %s\n' "$(printf '%s' "$cmd" | head -1)"; return 0 ;;
    esac
  fi

  # herdr — the ordinary road.
  if ! command -v herdr >/dev/null 2>&1; then
    printf 'UNKNOWN\therdr is not installed on this machine — the pane cannot be read\n'; return 0
  fi
  if hit="$(herdr_agent "$pane" "$wt")"; then
    state="$(printf '%s' "$hit" | cut -f2)"
    case "$state" in
      done|blocked|crashed|exited|error|failed)
        verdict_dead "$id" "the agent in $(printf '%s' "$hit" | cut -f1) is $state and left no terminal line"; return 0 ;;
      *)
        # alive is not the same as able to work: a restored session without its permissions is refused every tool
        if [ -x "$SCRIPT_DIR/eindri-revive.sh" ] && [ "$(meta_field "$STATE/$id.meta" harness)" != pi ]; then
          local rv
          rv="$(YMIR_STATE_DIR="$STATE" bash "$SCRIPT_DIR/eindri-revive.sh" check "$id" 2>/dev/null)"
          case "$rv" in
            unpermitted*) printf 'NOPERM\t%s\n' "${rv#*$'\t'}"; return 0 ;;
          esac
        fi
        printf 'ALIVE\tagent %s in %s (%s)\n' "$state" "$(printf '%s' "$hit" | cut -f1)" "$claim"; return 0 ;;
    esac
  fi
  if herdr_pane_exists "$pane"; then
    verdict_dead "$id" "the pane $pane holds no agent — a shell, an exit or a crash where a worker should stand"
    return 0
  fi
  verdict_dead "$id" "the pane $pane is gone, and no agent stands in ${wt:-the worktree}"
}

DEAD_FOUND=0
NOPERM_FOUND=0
judged=0
judge_rows() {  # the loop `check` and `sweep` share
  local id verdict evidence
  for id in "${LIVE_IDS[@]}"; do
    [ -n "$id" ] || continue
    IFS=$'\t' read -r verdict evidence <<<"$(judge "$id")"
    judged=$((judged + 1))
    printf '  "%s","%s","%s","%s"\n' "$id" "${verdict}" "$(meta_field "$STATE/$id.meta" window)" "$evidence"
    [ "$verdict" = DEAD ] && DEAD_FOUND=$((DEAD_FOUND + 1))
    if [ "$verdict" = DEAD ] && [ "$ACTION" = sweep ]; then
      correct "$id" "$evidence"
    fi
    if [ "$verdict" = NOPERM ]; then
      NOPERM_FOUND=$((NOPERM_FOUND + 1))
      if [ "$ACTION" = sweep ] && ! eindri_kind_delivered "$id" noperm; then
        eindri_queue_wake "seat $id is ALIVE BUT REFUSED EVERY TOOL: its Claude session was restored without --permission-mode dontAsk and its settings ($evidence) — restart it with: bin/agents/eindri-revive.sh revive $id"
        eindri_mark_kind "$id" noperm
      fi
    fi
  done
}

correct() {  # <id> <evidence> — write the truth, then hand it to Gná, ONCE
  local id=$1 evidence=$2 claim ts line kind commits
  claim="$(last_status "$id")"
  # A worker's own word is never overwritten by an inference: if the seat finished
  # between the verdict and this write, the finish stands and nothing is appended.
  standing_claim "$claim" && return 0
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  # A seat that FINISHED is not a seat that failed. Measured 2026-11-05: an errand
  # committed its work and stopped without the terminal `eindri-acclaim`; the sweep
  # called it DEAD, which is the wrong word for a finished job. If the pane says
  # done and the worktree carries commits, the verdict is FINISHED.
  kind=failed
  commits="$(git -C "$(sed -n 's/^worktree=//p' "$STATE/$id.meta" 2>/dev/null | head -1)" rev-list --count origin/main..HEAD 2>/dev/null || echo 0)"
  case "$evidence" in
    *"is done and left no terminal line"*|*"holds no agent"*) [ "${commits:-0}" -gt 0 ] && kind=finished ;;
  esac
  # quote the last checkpoint: "where the work stood" beats "the pane went quiet"
  local cp=""
  cp="$(bash "$SCRIPT_DIR/eindri-checkpoint.sh" show "$id" 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: raise SystemExit(0)
print(f"last checkpoint: {d.get(chr(34)+chr(115)+chr(116)+chr(101)+chr(112)+chr(34),"?")} (next: {d.get(chr(34)+chr(110)+chr(101)+chr(120)+chr(116)+chr(34),"?")})")' 2>/dev/null)"
  # A seat that filed its report did its work, whatever happened to its pane afterwards.
  # Measured 2026-12-10: four finished errands had their panes closed and were recorded `failed:`.
  [ -s "$STATE/eindri-reports/$id.md" ] && kind=reported
  # A seat that DIED with its work unfinished is seated again, once, from its branch (the engine
  # holds the rules and tells the helm). Only when that is not possible is it recorded failed.
  if [ "$kind" = failed ] && [ -x "$SCRIPT_DIR/../engine/ymir-engine.sh" ] \
     && BROKK_STATE_OVERRIDE="$STATE" "$SCRIPT_DIR/../engine/ymir-engine.sh" reseat "$id" >/dev/null 2>&1; then
    return 0
  fi
  if [ "$kind" = reported ]; then
    line="done: filed its report and left no terminal word — $evidence"
  elif [ "$kind" = finished ]; then
    line="done: finished with $commits commit(s) and no terminal word — ${cp:-no checkpoint saved}; run eindri-acclaim to close it"
  else
    line="failed: [liveness] the pane held no agent — $evidence (status claimed: ${claim})${cp:+ · $cp}"
  fi
  printf '%s\n' "$line" >>"$STATE/$id.status"
  printf 'liveness=dead corrected=%s evidence=%s\n' "$ts" "$evidence" >>"$STATE/$id.meta" 2>/dev/null || true
  eindri_kind_delivered "$id" dead && return 0
  # An abandoned errand is remembered too, with why (the Allfather, 2026-11-12): the worker
  # never reached its own episode, so the sweep writes the one it can — the verdict and its
  # evidence. Once per death (the delivered mark above); the well never holds back the wake.
  if [ -x "$SCRIPT_DIR/../records/mimir.sh" ]; then
    timeout 15 "$SCRIPT_DIR/../records/mimir.sh" observe \
      "eindri $id abandoned ($kind): $line (written by eindri-liveness: the worker left no episode of its own)" \
      --source eindri-liveness --task "$id" --tags "eindri,abandoned,$kind" --shape behaviour --force >/dev/null 2>&1 || true
  fi
  # quote the last checkpoint: "where the work stood" beats "the pane went quiet"
  local cp=""
  cp="$(bash "$SCRIPT_DIR/eindri-checkpoint.sh" show "$id" 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: raise SystemExit(0)
print(f"last checkpoint: {d.get(chr(34)+chr(115)+chr(116)+chr(101)+chr(112)+chr(34),"?")} (next: {d.get(chr(34)+chr(110)+chr(101)+chr(120)+chr(116)+chr(34),"?")})")' 2>/dev/null)"
  # `dead-woke`: the arm already woke the helm for this death (ymir_runtime.watch). The record and the
  # well's episode above are still written here; only the second wake is left out.
  if eindri_kind_delivered "$id" dead-woke; then
    :
  elif [ "$kind" = reported ]; then
    eindri_queue_wake "seat $id FINISHED: its report is filed, no terminal word — read $STATE/eindri-reports/$id.md and close it"
  elif [ "$kind" = finished ]; then
    eindri_queue_wake "seat $id FINISHED: $commits commit(s) in its worktree, pane done, no terminal word — review and close it"
  else
    eindri_queue_wake "seat $id is DEAD: $evidence (status said: ${claim}) — corrected at the sweep by bin/agents/eindri-liveness.sh"
  fi
  eindri_mark_kind "$id" dead
}

# `archive` moves the files of CLOSED records older than N days (default 14) into
# $STATE/archive/eindri/, so the arm's other sweeps stop globbing them too. Nothing is deleted;
# `archive --restore <id>` brings one back. `--dry-run` lists what would move.
if [ "$ACTION" = archive ]; then
  days=14; dry=0; restore=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --days|--restore)
        # a flag with no value would leave `shift 2` failing at $#=1 and loop forever
        [ $# -ge 2 ] || { printf 'archive: %s wants a value\n' "$1" >&2; exit 2; }
        if [ "$1" = --days ]; then days=$2; else restore=$2; fi
        shift 2 ;;
      --dry-run) dry=1; shift ;;
      *) printf 'usage: eindri-liveness.sh archive [--days N] [--dry-run] [--restore <id>]\n' >&2; exit 2 ;;
    esac
  done
  case "$days" in ''|*[!0-9]*) printf 'archive: --days wants a number\n' >&2; exit 2 ;; esac
  dest="$STATE/archive/eindri"
  if [ -n "$restore" ]; then
    case "$restore" in */*|'') printf 'archive: a bare id, please\n' >&2; exit 2 ;; esac
    n=0
    for f in "$dest/$restore".*; do
      [ -e "$f" ] || continue
      mv -n "$f" "$STATE/" && n=$((n + 1))
    done
    printf 'archive: restored %s file(s) of %s\n' "$n" "$restore"; exit 0
  fi
  mkdir -p "$dest" || exit 1
  moved=0
  for f in "$STATE"/*.meta; do
    [ -f "$f" ] || continue
    id=${f##*/}; id=${id%.meta}
    closed_claim "$id" || continue
    # a record still owed to a person is not finished: the sweep skips it, the archive leaves it
    owed_claim "$(last_status "$id")" && continue
    # age by the last write to the status file: an errand closed 2 days ago is not old
    if [ -z "$(find "$STATE/$id.status" -maxdepth 0 -mtime "-$days" 2>/dev/null)" ]; then
      if [ "$dry" = 1 ]; then printf 'would archive %s\n' "$id"; else
        for g in "$STATE/$id".*; do [ -e "$g" ] && mv -n "$g" "$dest/"; done
      fi
      moved=$((moved + 1))
    fi
  done
  printf 'archive: %s closed record(s) %s older than %s days -> %s\n' "$moved" "$([ "$dry" = 1 ] && echo 'would move,' || echo moved,)" "$days" "$dest"
  exit 0
fi

mapfile -t LIVE_IDS < <(seats "$@")
printf 'liveness[%s]{seat,verdict,pane,evidence}:\n' "${#LIVE_IDS[@]}"
if [ $# -eq 0 ]; then printf '# %s record(s) left alone (closed, or with no status line); archive the old ones with: eindri-liveness.sh archive\n' "$(count_closed)"; fi
judge_rows "$@" || true
if [ $((DEAD_FOUND + NOPERM_FOUND)) -gt 0 ] && [ "$ACTION" != sweep ]; then
  printf 'help: bin/agents/eindri-liveness.sh sweep — correct these records and wake the seat\n' >&2
  exit 3
fi
[ "$DEAD_FOUND" -gt 0 ] && exit 3
[ "$NOPERM_FOUND" -gt 0 ] && exit 3
exit 0
