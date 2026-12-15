#!/usr/bin/env bash
# eindri-control.sh — the CONTROL plane: allowlisted lifecycle verbs for a
# seated Eindri, addressed by agent name or pane. No arbitrary text, no raw keys.
#
#   bin/agents/eindri-control.sh interrupt <agent-or-pane>   # cancel the running turn
#   bin/agents/eindri-control.sh exit <agent-or-pane>        # stop the agent; its worktree goes with it when
#                                                            # merged and clean, else it is kept and named
#   bin/agents/eindri-control.sh read <agent-or-pane>        # read its current output
#   bin/agents/eindri-control.sh life <errand-id> <event> [detail]
#                                                            # append one lifecycle event (seated, reported,
#                                                            # closed, closed-by-hand, vanished-by-hand)
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'eindri-control.sh — the CONTROL plane: allowlisted lifecycle verbs for a seated Eindri, addressed by agent name or pane.'; exit 0 ;; esac; fi
set -u
VERB="${1:-}"; TARGET="${2:-}"
[ -n "$VERB" ] && [ -n "$TARGET" ] || { printf 'error: usage: bin/agents/eindri-control.sh <interrupt|exit|read|life> <agent-or-pane|errand-id>\n' >&2; exit 2; }
# The lifecycle writer works on a machine with no herdr; the pane verbs need it.
case "$VERB" in life) ;; *) command -v herdr >/dev/null 2>&1 || { printf 'error: herdr not on PATH\n' >&2; exit 1; } ;; esac

# The landed test is SHARED with bin/forge/reap.sh — one answer to "is this branch in the base?", so the
# seat's exit and the sweep can never disagree about a squash-merged branch (plan 403 §6.3).
# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../forge/landed-lib.sh" || {
  printf 'error: bin/forge/landed-lib.sh is missing — the exit cannot judge a worktree\n' >&2; exit 1; }

# Every shelf an errand's records may stand on: the caller's override, the home's state (resolved by
# bin/vault/hoard-lib.sh, never guessed), the seat's own state, then this tree's state.
errand_state_dirs() {  # <errand-id> -> one dir per line
  local id=$1 root state=""
  root="$(dirname "${BASH_SOURCE[0]}")/../.."
  # shellcheck source=/dev/null
  . "$root/bin/vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir state 2>/dev/null
  printf '%s\n' "${BROKK_STATE_OVERRIDE:-}" "$state" "${XDG_STATE_HOME:-$HOME/.local/state}/ymir/seats/$id" "$root/state"
}

# A CLOSED SEAT IS NOT IDLE (2026-12-14). bin/seat/seat-reap.sh stamps .<id>.idle-since while a seat sits finished;
# its own retirement clears it (clear_idle), but a close through this verb (and so `ymir_errand close`) left it,
# and Eir's seatreap kept reporting a seat that was already gone. The handoff sweep likewise stamps
# .<id>.handoff-idle while a seat reads idle; a closed seat must not carry either look into its next seating.
# The exit clears both on every shelf.
clear_idle_marker() {  # <errand-id>
  local id=$1 d
  case "$id" in ""|*/*|.*) return 0 ;; esac
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    rm -f "$d/.$id.idle-since" "$d/.$id.handoff-idle" 2>/dev/null || true
  done < <(errand_state_dirs "$id")
}

# ONE LIFECYCLE RECORD PER ERRAND (plan 438). The errand's life is written once, here, as an
# append-only file state/errands/<id>.life: one `<utc>	<event>	<detail>` line per event. Every
# other door reads this record instead of guessing from a pane or a status line. `closed` is
# terminal; a hand-close is recorded `closed-by-hand`; `vanished-by-hand` is accepted as terminal
# too (the sapient supervisor's own word for the same fact).
life_state_dir() {  # the one state shelf the writer owns
  local root state="" d
  root="$(dirname "${BASH_SOURCE[0]}")/../.."
  # shellcheck source=/dev/null
  . "$root/bin/vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir state 2>/dev/null
  d="${BROKK_STATE_OVERRIDE:-${state:-$root/state}}"
  printf '%s' "$d"
}

life_append() {  # <errand-id> <event> [detail]
  local id=$1 event=$2 detail=${3:-} dir
  case "$id" in ""|.*|*/*|*..*|*[!A-Za-z0-9._-]*) return 1 ;; esac
  case "$event" in seated|reported|closed|closed-by-hand|vanished-by-hand) ;; *) return 1 ;; esac
  detail="$(printf '%s' "$detail" | tr '\t\r\n' '   ')"
  dir="$(life_state_dir)/errands"
  mkdir -p "$dir" 2>/dev/null || return 1
  printf '%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$event" "$detail" >>"$dir/$id.life" 2>/dev/null || return 1
}

# The worktree an errand made: what its meta records, else <this tree>/.yggdrasil/<id>.
errand_worktree() {  # <errand-id> -> path, or nothing
  local id=$1 root d wt
  case "$id" in */*|.*) return 0 ;; esac
  root="$(dirname "${BASH_SOURCE[0]}")/../.."
  while IFS= read -r d; do
    [ -n "$d" ] && [ -r "$d/$id.meta" ] || continue
    wt="$(sed -n 's/^worktree=//p' "$d/$id.meta" | tail -1)"
    [ -n "$wt" ] && [ -d "$wt" ] && { printf '%s' "$wt"; return 0; }
  done < <(errand_state_dirs "$id")
  [ -d "$root/.yggdrasil/$id" ] && printf '%s' "$root/.yggdrasil/$id"
  return 0
}

# The pane an exit must close. The close door (`ymir_errand close`) hands an errand id, and herdr knows only
# pane ids: `pane close <errand-id>` failed unseen and the pane stayed open (P-0138). The id is turned into the
# pane its meta records, and that pane is named only while it still stands in the errand's worktree: herdr may
# have given the id of a closed pane to another seat.
errand_pane() {  # <errand-id> -> pane id, or nothing
  local id=$1 d pane="" wt cwd
  case "$id" in ""|*/*|.*) return 0 ;; esac
  while IFS= read -r d; do
    [ -n "$d" ] && [ -r "$d/$id.meta" ] || continue
    pane="$(sed -n 's/^seat_pane=//p' "$d/$id.meta" | tail -1)"
    [ -n "$pane" ] && break
  done < <(errand_state_dirs "$id")
  [ -n "$pane" ] || return 0
  wt="$(errand_worktree "$id")"
  if [ -n "$wt" ]; then
    cwd="$(herdr pane list 2>/dev/null | python3 -c 'import json,sys
for p in json.load(sys.stdin)["result"]["panes"]:
    if p.get("pane_id") == sys.argv[1]:
        print(p.get("cwd") or "")' "$pane" 2>/dev/null)"
    case "$cwd" in "$wt"|"$wt"/*) ;; *) return 0 ;; esac
  fi
  printf '%s' "$pane"
}

# Remove the errand's worktree when nothing is owed; otherwise keep it and say what is.
retire_worktree() {  # <errand-id> -> one clause for the exit line, or nothing
  local wt main branch sha dirty why="" p c
  wt="$(errand_worktree "$1")"
  [ -n "$wt" ] || return 0
  # only a LINKED worktree under a .yggdrasil/ is a seat's to remove — never a main checkout
  case "$wt" in */.yggdrasil/*) ;; *) return 0 ;; esac
  [ -f "$wt/.git" ] || return 0
  wt="$(readlink -f "$wt")"
  main="$(git -C "$wt" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  [ -n "$main" ] || { printf 'worktree KEPT: %s (git cannot read it)' "$wt"; return 0; }
  branch="$(git -C "$wt" symbolic-ref --quiet --short HEAD)" || branch="detached"
  full="$(git -C "$wt" rev-parse HEAD 2>/dev/null)"
  sha="$(git -C "$wt" rev-parse --short HEAD 2>/dev/null)"
  git -C "$main" fetch --quiet origin >/dev/null 2>&1
  base="$(landed_base "$main")" || base=""
  if ! dirty="$(git -C "$wt" status --porcelain 2>/dev/null)"; then why="git status failed"
  elif [ -n "$dirty" ]; then why="$(printf '%s\n' "$dirty" | grep -c .) uncommitted change(s)"
  elif [ "$branch" = detached ]; then why="detached HEAD"
  elif [ -z "$base" ]; then why="origin/HEAD cannot be resolved (git -C $main remote set-head origin -a)"
  elif ! landed_in "$main" "$base" "$full"; then why="not merged into $(landed_name "$base")"
  else
    for p in /proc/[0-9]*; do
      c="$(readlink "$p/cwd" 2>/dev/null)" || continue
      case "$c" in "$wt"|"$wt"/*) why="a process still stands in it"; break ;; esac
    done
  fi
  [ -n "$why" ] || git -C "$main" worktree remove "$wt" >/dev/null 2>&1 || why="git refused to remove it"
  if [ -z "$why" ]; then
    printf 'worktree removed (%s is merged and clean)' "$branch"
  else
    printf 'worktree KEPT: %s @ %s — %s — %s' "$branch" "$sha" "$why" "$wt"
  fi
}

case "$VERB" in
  interrupt)
    # Deliver the interrupt key sequence; the agent keeps running.
    herdr agent send-keys "$TARGET" ctrl+c >/dev/null 2>&1 \
      && printf 'eindri-control[1]{verb,target,state}:\n  "interrupt","%s","delivered"\n' "$TARGET" \
      || { printf 'eindri-control[1]{verb,target,state}:\n  "interrupt","%s","failed"\n' "$TARGET" >&2; exit 1; } ;;
  exit)
    # Stop the agent AND THE WORK IT STARTED. Then the worktree it made: gone when its
    # branch is landed in origin/HEAD and the tree is clean, else KEPT and named in the
    # exit line, so the helm learns what is still owed (plan 403). The branch is never
    # deleted here — that is bin/forge/reap.sh's act.
    # A seat that has already lost its pane (the common close path) must not turn a
    # successful stop into a failure: the WORK is what this verb guarantees, and
    # seat-stop.sh is the judge of that (measured 2026-10-24: close returned rc=1 on a
    # seat whose work had stopped cleanly).
    # A pane that closes while its worker lives on is the fault of 2026-10-24: a seat was
    # closed and a process waiting on the model lock survived, to be killed by hand.
    # A closed errand leaves the governor's paused list BEFORE its pane closes (P-0179): a worker stopped with
    # SIGSTOP outlived the close, and the next chill pass sent it SIGCONT and it ran again.
    _sd="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    bash "$_sd/../fleet/governor.sh" chill forget "$TARGET" "$(errand_worktree "$TARGET")" >/dev/null 2>&1 || \
      printf 'eindri-control[1]{verb,target,warn}:\n  "exit","%s","the governor could not drop it from its paused list — run bin/fleet/governor.sh chill forget %s"\n' "$TARGET" "$TARGET" >&2
    _pane="$(errand_pane "$TARGET")"
    herdr pane close "${_pane:-$TARGET}" >/dev/null 2>&1 || true
    herdr agent release-agent "${_pane:-$TARGET}" >/dev/null 2>&1 || true
    if [ -x "$_sd/seat-stop.sh" ]; then
      "$_sd/seat-stop.sh" "$TARGET" >/dev/null 2>&1 || \
        printf 'eindri-control[1]{verb,target,warn}:\n  "exit","%s","a process in its worktree survived the stop — run bin/agents/seat-stop.sh %s"\n' "$TARGET" "$TARGET" >&2
    fi
    _wt="$(retire_worktree "$TARGET")"
    clear_idle_marker "$TARGET"
    life_append "$TARGET" closed "stopped (pane and worktree processes)" || true
    printf 'eindri-control[1]{verb,target,state}:\n  "exit","%s","stopped (pane and worktree processes)%s"\n' "$TARGET" "${_wt:+ · $_wt}" ;;
  read)
    herdr agent read "$TARGET" 2>/dev/null || true ;;
  life)
    _ev="${3:-}"; _detail="${4:-}"
    [ -n "$_ev" ] || { printf 'error: usage: bin/agents/eindri-control.sh life <errand-id> <seated|reported|closed|closed-by-hand|vanished-by-hand> [detail]\n' >&2; exit 2; }
    life_append "$TARGET" "$_ev" "$_detail" || { printf 'error: life: refused event %s for %s\nhelp: event is seated|reported|closed|closed-by-hand|vanished-by-hand; id is a plain name\n' "$_ev" "$TARGET" >&2; exit 2; }
    printf 'eindri-control[1]{verb,target,state}:\n  "life","%s","%s"\n' "$TARGET" "$_ev" ;;
  *)
    printf 'error: verb %s not allowlisted (interrupt|exit|read|life)\n' "$VERB" >&2; exit 2 ;;
esac
