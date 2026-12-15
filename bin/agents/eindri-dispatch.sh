#!/usr/bin/env bash
# eindri-dispatch.sh — the errand loop: ONE command per errand (plan 42
# Part III-b, the automation law).
#
# Implements the whole handoff path:
#   new    -> waves registry -> brief (bin/agents/erindi-brief.sh) -> state/<id>.meta
#             -> backlog row (flock) -> arm the task (bin/agents/eindri-arm.sh) -> spawn
#   close  -> the arm/coordinator's close hook: result file -> backlog state
#             -> Forseti review verdict -> rune
#   review -> record the acceptance verdict (the Forseti door)
#   status -> the fleet ledger, one command
#
# Usage:
#   eindri-dispatch.sh scout <id> "<question>" [--seat X] [--figure F]   # a recon errand from one question
#   eindri-dispatch.sh new <id> [<repo>] [--scout|--mode <mode>]
#                      [--title T] [--scope S] [--done D] [--wave N]
#                      [--harness H] [--backend tmux|herdr] [--dry-run]
#   eindri-dispatch.sh close <id> [--verdict pass|return|fail] [--note "…"]
#   eindri-dispatch.sh review <id> pass|return [--note "…"]
#   eindri-dispatch.sh status [--wave N]
#   eindri-dispatch.sh --version
#
# Env: BROKK_HOME / BROKK_DATA_OVERRIDE / BROKK_STATE_OVERRIDE (like the
# siblings); BROKK_WAVES_OVERRIDE for the waves registry.
#
# Exit: 0 ok, 1 error, 2 usage.
set -u

VERSION="1.0.0"
# shellcheck disable=SC1091
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ymir-platform.sh" 2>/dev/null || true
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
# The operator's home, resolved by the ONE resolver (bin/vault/hoard-lib.sh) — never
# restated. The four-shelf skill walk below reads the home shelf from here, and
# $HOME/Documents/ymirhome is NOT a default: it is one machine's layout.
# shellcheck disable=SC1091
. "$SCRIPT_DIR/../vault/hoard-lib.sh" 2>/dev/null || true
if command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi
YMIR_HOME="${YMIR_HOME:-${BROKK_ROOT_OVERRIDE:-$ROOT}}"
export YMIR_HOME
BROKK_HOME="${BROKK_HOME:-${BROKK_ROOT_OVERRIDE:-$ROOT}}"
# THE RECORDS ARE THE OPERATOR'S, NOT THE CODE TREE'S (2026-11-15). data/ lives in the home's hoard
# (<home>/hodd/data), and a code root has none of its own — deriving it from BROKK_HOME is how the
# heart came to read a repo's empty data/ while the rosters sat in the home. One resolver, as everywhere.
DATA="${BROKK_DATA_OVERRIDE:-}"
if [ -z "$DATA" ]; then
  if ! declare -f hoard_data_dir >/dev/null 2>&1; then
    for _hl in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$ROOT/bin/vault/hoard-lib.sh"; do
      [ -r "$_hl" ] && { . "$_hl"; break; }
    done
    unset _hl
  fi
  declare -f hoard_data_dir >/dev/null 2>&1 && hoard_data_dir DATA 2>/dev/null
  [ -n "${DATA:-}" ] || DATA="$BROKK_HOME/data"
fi
STATE="${BROKK_STATE_OVERRIDE:-}"
# The errands' STATE is the home's too (2026-12-14), as einherjar-spawn.sh writes it: run from the pin, BROKK_HOME is
# the release and its state/ a frozen scratch. Override → the home's state (bin/vault/hoard-lib.sh) → the tree's.
if [ -z "$STATE" ] && declare -f hoard_state_dir >/dev/null 2>&1; then hoard_state_dir STATE 2>/dev/null || STATE=""; fi
STATE="${STATE:-$BROKK_HOME/state}"
WAVES="${BROKK_WAVES_OVERRIDE:-$DATA/waves.yaml}"
BACKLOG="$DATA/backlog.md"
# THE LOCK IS RUNTIME, NOT RECORD (plan 331, 2026-11-21): it lived beside the backlog in hodd/data, and Eir's hoard
# surface named it on every seat ("a runtime artefact inside the record"). It now lives on the home's state shelf;
# a test that overrides the data shelf keeps its lock there, so it never touches a real home.
if [ -n "${BROKK_DATA_OVERRIDE:-}" ]; then LOCK="$DATA/backlog.lock"
else
  LOCK="${STATE%/}/eindri/backlog.lock"
  mkdir -p "${LOCK%/*}" 2>/dev/null || { say "dispatch: the state lock folder ${LOCK%/*} cannot be made — runtime state never lands in the record (plan 442)"; exit 1; }
fi

say() { printf '%s\n' "$*"; }

# THE SEAT IS PART OF THE CLOSE. Measured 2026-11-10: `close` moved the backlog to
# review and left the herdr workspace `eindri-<id>` standing, so a finished errand
# kept a pane — and after a herdr restart, a restored bare shell — in the hall
# forever. One door closes it (bin/seat/seat-reap.sh), and it refuses a live agent.
seat_close() { # <id> <why> — the close hand's answer is no longer swallowed
  local id=$1 why=${2:-handoff} out n
  [ -n "$id" ] || return 0
  [ -x "$SCRIPT_DIR/../seat/seat-reap.sh" ] || return 0
  out="$(BROKK_HOME="$BROKK_HOME" BROKK_STATE_OVERRIDE="$STATE" "$SCRIPT_DIR/../seat/seat-reap.sh" "$id" 2>&1)" || true
  case "$out" in
    *refused*|*"no herdr workspace"*|*"needs-decision"*)
      say "seat close refused for $id — $(printf '%s' "$out" | tail -1 | sed 's/^ *//')"
      n="$(cat "$STATE/$id.seat-kept" 2>/dev/null || true)"
      case "$n" in ''|*[!0-9]*) n=0 ;; esac
      n=$((n+1)); printf '%s' "$n" >"$STATE/$id.seat-kept"
      if [ "$n" -ge 3 ]; then
        printf 'check: seat %s kept %s sweeps running — %s\n' "$id" "$n" "$(printf '%s' "$out" | tail -1 | sed 's/^ *//')" >>"$STATE/.wake-queue"
      fi
      ;;
  esac
  return 0
}

meta_write() { # <id> <key=value>...
  local id=$1; shift
  mkdir -p "$STATE"
  : > "$STATE/$id.meta.tmp"
  for kv in "$@"; do printf '%s\n' "$kv" >> "$STATE/$id.meta.tmp"; done
  mv "$STATE/$id.meta.tmp" "$STATE/$id.meta"
}

meta_get() { # <id> <key> -> value
  grep "^$2=" "$STATE/$1.meta" 2>/dev/null | tail -1 | cut -d= -f2- || true
}

backlog_append() { # id wave kind title status
  mkdir -p "$DATA"
  if [ ! -f "$BACKLOG" ]; then
    printf '%s\n' \
      '# The errand ledger (plan 42 — the fleet backlog, one writer)' \
      '' \
      '| id | wave | kind | status | title |' \
      '|---|---|---|---|---|' > "$BACKLOG"
  fi
  exec 9>"$LOCK"
  flock 9
  printf '| %s | %s | %s | %s | %s |\n' "$1" "$2" "$3" "$4" "${5//|/\\|}" >> "$BACKLOG"
  flock -u 9
  exec 9>&-
}

backlog_set_status() { # id newstatus [note]
  [ -f "$BACKLOG" ] || return 1
  local tmp; tmp="$BACKLOG.tmp"
  exec 9>"$LOCK"
  flock 9
  awk -v id="$1" -v st="$2" -v n="${3-}" '
    BEGIN { FS="|"; OFS="|" }
    {
      f = $2; gsub(/^ +| +$/, "", f)
      if (f == id) {
        $4 = " " st
        if (n != "") $5 = " " n
      }
    }
    { print }
  ' "$BACKLOG" > "$tmp" && mv "$tmp" "$BACKLOG"
  flock -u 9
  exec 9>&-
}

wave_gate() { # wave -> gate name or empty
  [ -f "$WAVES" ] || return 0
  awk -v w="$1" '
    /^[a-zA-Z]:/ { key=$1; gsub(":","",key) }
    $0 ~ "^  gate:" && key==w { sub("^  gate: *",""); print }' "$WAVES"
}

spawn_args() { # id repo scout-ish...
  say "spawn: $(realpath "$SCRIPT_DIR/einherjar-spawn.sh")"
}

cmd_new() {
  local REPLY_TO= id repo KIND=ship MODE= SCOUT=0 WAVE= TITLE= SCOPE= DONE= HARNESS= BACKEND= SEAT= NO_SEAT= FIGURE= SKILLS= DRY=0 DELIVERY=
  local POS=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --scout) SCOUT=1 ;;
      --mode) MODE="${2-}"; shift ;;
      --mode=*) MODE=${1#--mode=} ;;
      --title) TITLE="${2-}"; shift ;;
      --title=*) TITLE=${1#--title=} ;;
      --scope) SCOPE="${2-}"; shift ;;
      --done) DONE="${2-}"; shift ;;
      --wave) WAVE="${2-}"; shift ;;
      --harness) HARNESS="${2-}"; shift ;;
      --backend) BACKEND="${2-}"; shift ;;
      --seat) SEAT="${2-}"; shift ;;
      --seat=*) SEAT=${1#--seat=} ;;
      --no-seat) NO_SEAT=1 ;;
      --reply-to) REPLY_TO="${2-}"; shift ;;
      --reply-to=*) REPLY_TO=${1#--reply-to=} ;;
      --figure) FIGURE="${2-}"; shift ;;
      --figure=*) FIGURE=${1#--figure=} ;;
      --skills) SKILLS="${2-}"; shift ;;
      --skills=*) SKILLS=${1#--skills=} ;;
      --no-skill) NO_SKILL=1 ;;
      --dry-run) DRY=1 ;;
      *) POS+=("$1") ;;
    esac
    shift
  done
  id="${POS[0]-}"
  repo="${POS[1]-}"
  [ -n "$id" ] || { echo "error: task-id required (new <id> [repo])" >&2; exit 2; }
  # R1 (plan 365): no ask without a return address. A dry run may go without; a real errand may not.
  if [ "$DRY" != 1 ] && [ -z "${YMIR_REPLY_TO_OPTIONAL:-}" ]; then
    REPLY_TO="$(bash "$SCRIPT_DIR/reply-to.sh" resolve ${REPLY_TO:+--reply-to "$REPLY_TO"})" || exit 2
    bash "$SCRIPT_DIR/reply-to.sh" record "$id" "$REPLY_TO"
    export YMIR_REPLY_TO="$REPLY_TO"
    # A Hermes session cannot be typed into from outside: its answer comes back by a WAITER the sender starts now,
    # as a background task of its own harness, so that the waiter's exit is the wake. (answer.sh wait)
    case "$REPLY_TO" in hermes:*) echo "return road: start this as a background task so the answer wakes you →  bash bin/agents/answer.sh wait $id" >&2 ;; esac
  fi
  case "$id" in */*|.*|*' '*) echo "error: invalid task-id '$id'" >&2; exit 2 ;; esac

  # THE HANDOFF MINIMUM (the law): refuse to dispatch a naked smith
  [ -n "$TITLE" ] || { echo "error: --title (mission) is required — an errand is never dispatched without it" >&2; exit 2; }
  [ -n "$DONE" ] || { echo "error: --done (definition of done) is required — the arm and the verdict depend on it" >&2; exit 2; }
  [ -n "$SEAT" ] || [ -n "${NO_SEAT:-}" ] || {
    echo "error: --seat <alias> is required (or --no-seat for a pure code errand) — the smith must know its machine" >&2; exit 2; }
  if [ -n "${NO_SEAT:-}" ]; then SEAT=standalone; fi
  # THE CRAFT: every errand names its figure card and its skills (the house
  # law: skills are loaded before a task, never improvised). Refused without
  # either, unless --no-skill declares deliberately none.
  local craft_ok=0 CARD=""
  if [ -n "$FIGURE" ]; then
    for c in "$ROOT/.agents/agents/$FIGURE.md" "$ROOT/.agents/agents/${FIGURE}"*.md; do
      [ -f "$c" ] && { CARD="$c"; craft_ok=1; break; }
    done
  fi
  [ -n "$SKILLS" ] && craft_ok=1
  if [ "$craft_ok" = 0 ] && [ -z "${NO_SKILL:-}" ]; then
    echo "error: the craft is missing — give --figure <name> (its card in .agents/agents/) and/or --skills 'a b'. A smith without a craft is refused (--no-skill declares none deliberately)." >&2
    exit 2
  fi

  if [ "$SCOUT" = 1 ]; then KIND=scout; DELIVERY=report; else
    [ -n "$MODE" ] || MODE=local-only
    case "$MODE" in direct-PR|local-only|no-mistakes|batch) ;; *) echo "error: bad --mode $MODE" >&2; exit 2 ;; esac
    DELIVERY="$(bash "$SCRIPT_DIR/delivery-mode.sh" canonical "$MODE" 2>/dev/null | tr -d '\n')"
  fi
  [ -n "$WAVE" ] || WAVE="A"

  # the wave gate: a wave whose gate row is not closed refuses to dispatch
  local gate force=0
  gate=$(wave_gate "$WAVE")
  if [ -n "$gate" ] && [ -z "$(git -C "$ROOT" log --oneline -1 --grep="$gate" 2>/dev/null)" ]; then
    echo "error: wave $WAVE waits on gate '$gate' (not found in git log)" >&2
    exit 1
  fi

  # 1) the brief (the errand book): Refuses to overwrite an existing brief.
  local brief_rc=0
  if [ -x "$SCRIPT_DIR/erindi-brief.sh" ]; then
    if [ "$KIND" = scout ]; then
      "$SCRIPT_DIR/erindi-brief.sh" "$id" "${repo:-$ROOT}" --scout >/dev/null 2>&1 || brief_rc=$?
    else
      "$SCRIPT_DIR/erindi-brief.sh" "$id" "${repo:-$ROOT}" --mode "$MODE" >/dev/null 2>&1 || brief_rc=$?
    fi
  fi
  [ "$brief_rc" = 0 ] || echo "warn: erindi-brief exit $brief_rc (brief exists? continuing)" >&2
  # fill the brief with THIS errand's mission (the book's title/scope/done)
  local brief="$DATA/$id/brief.md"
  if [ -f "$brief" ]; then
    local tx="$TITLE"
    [ -n "$SCOPE" ] && tx="$tx\n\nScope: $SCOPE"
    [ -n "$DONE" ] && tx="$tx\n\nDefinition of done: $DONE"
    [ -n "$tx" ] && sed -i "s/{TASK}/$(printf '%s' "$tx" | sed 's/[&\\/]/\\&/g')/" "$brief" 2>/dev/null || true
  fi

  # 1b) the errand's OWN PLANNING DOCUMENT (the Allfather's ask: Brokk hands
  # every Eindri its own plan): data/<id>/plan.md — wave + gate, the machine
  # card of the target seat, the standing laws, the channels, the citations
  local plan="$DATA/$id/plan.md"
  mkdir -p "$DATA/$id"
  {
    printf '# Plan — errand %s (wave %s)  \n\n' "$id" "$WAVE"
    printf 'kind: %s · mode: %s · created: %s\n\n' "$KIND" "${MODE:-scout}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '**Mission:** %s\n\n' "${TITLE:-$id}"
    [ -n "$SCOPE" ] && printf '**Scope:** %s\n\n' "$SCOPE"
    [ -n "$DONE" ] && printf '**Definition of done:** %s\n\n' "$DONE"
    local gate; gate=$(wave_gate "$WAVE")
    [ -n "$gate" ] && printf '**Wave gate (must be closed):** %s\n\n' "$gate"
    printf '**Seat:** %s\n\n' "$SEAT"
    printf '**Environment:** harness=%s · model=%s · effort=%s · isolation=%s\n\n' "${HARNESS:-auto}" "${MODEL:-default}" "${EFFORT:-default}" "${ISOLATION:-auto}"
    printf '**Craft (figure + skills — LOAD BEFORE YOU ACT):**\n\n'
    if [ -n "$FIGURE" ]; then
      printf '%s\n' "- figure: \`$FIGURE\` — card at \`${CARD#.}\` (read it: role, permissions, capabilities)"
      [ -n "$CARD" ] || printf '%s\n' "  (card not found — say so; never improvise the role)"
    fi
    for s in ${SKILLS:-}; do
      # Three shelves, in order. A shipped skill always wins a name collision on
      # purpose: the project's craft must be the same on every machine.
      if [ -f "$ROOT/.agents/skills/$s/SKILL.md" ]; then
        printf '%s\n' "- skill: \`$s\` → .agents/skills/$s/SKILL.md (load it before acting)"
      elif [ -f "$ROOT/.agents/skills-local/$s/SKILL.md" ]; then
        printf '%s\n' "- skill: \`$s\` → .agents/skills-local/$s/SKILL.md (LOCAL to this machine, not published — load it before acting)"
      elif [ -f "$YMIR_HOME/.agents/skills/$s/SKILL.md" ]; then
        printf '%s\n' "- skill: \`$s\` → the Allfather's home shelf, .agents/skills/$s/SKILL.md (their project craft — load it before acting)"
      elif [ -f "$HOME/.pi/agent/skills/$s/SKILL.md" ]; then
        printf '%s\n' "- skill: \`$s\` → ~/.pi/agent/skills/$s/SKILL.md (load it before acting)"
      else
        printf '%s\n' "- skill: \`$s\` — NOT FOUND in .agents/skills, .agents/skills-local, the home shelf, or the pi skills. Find it: bash bin/agents/skill-find.sh \"$s\". If it is genuinely absent, report the gap — do not improvise."
      fi
    done
    [ -z "$FIGURE" ] && [ -z "$SKILLS" ] && printf '%s\n' "(no craft given — declared --no-skill)"
    printf '\n'
    # the target seat's card, when seated over the private home
    local seat="${SEAT-}"
    if [ -n "$seat" ] && [ -f "$BROKK_HOME/hodd/data/machines.md" ]; then
      printf '**The seat you work on (card):**\n\n'
      grep -iE "^\| *\`?${seat}\`? *|\|.*${seat}.*\|" "$BROKK_HOME/hodd/data/machines.md" 2>/dev/null | head -3
      printf '\nFull registry: `hodd/data/machines.md`\n\n'
    fi
    printf '**The standing laws (the errand book):**\n\n'
    printf '1. No sudo — a root need is reported, never taken.\n'
    printf '2. Named-file staging only — never `git add -A` (the 2026-09-17 scar).\n'
    printf '3. Append-only surfaces never rewrite (runes · rules · fixes · daily).\n'
    printf '4. Private data stays in the home; keys by path, never inline.\n'
    printf '5. The circle and the ward for the wire (aliases · ~/.ssh keys).\n'
    printf '6. The shared vault serializes — one writer per wave; a busy home repo means wait.\n'
    printf '7. Close with the report contract: result, rune, Allfather tail, well lesson.\n'
    printf '8. The wall rule: a blocker is reported with its exact output.\n\n'
    printf '**Channels (talk to Brokk):**\n\n'
    printf '%s\n' "- ask a question: write \`data/$id/questions/q-<n>.md\` — Brokk answers in \`answers/\`"
    printf '%s\n' "- steer arrives in \`data/$id/inbox/\` (acked by your arm)"
    printf '%s\n' "- completion marker: \`state/$id.done\` — your arm files the close hook"
    [ -n "${REPLY_TO:-}" ] && printf '\n**Return address (plan 365 R1):** `%s` — you were sent by them. When you stop, write the handoff (`bin/agents/report.sh write %s …`) and answer with `bin/agents/answer.sh %s`; you cannot end without it.\n' "$REPLY_TO" "$id" "$id"
    printf '\n**Research (plan 365 H1):** ask before you read — research goes through `ymir_research` (Huginn: Firecrawl first, the answer kept). A kept answer is reused before any new fetch; do not read the web raw.\n'
    printf '\n**Expected close (the report contract):** write \`data/%s/result.md\`; the arm files the close hook, a rune is carved, and the Allfather tail + well lesson follow (law 7).\n' "$id"
    printf '\n**History (same wave):**\n\n'
    grep "| $id |" "$BACKLOG" 2>/dev/null | sed 's/^/  /' | head -5
    printf '\n**Citations:** plan 42 (\`%s\`), the errand book Part III-b (incl. the handoff minimum), Part II-c (per-machine), Part II-e (the mill).\n' "${PLAN42_REF:-svartalfaheim/whynotproductions/projects/ymir/plans/42-federation-single-heart.md}"
  } > "$plan"
  printf '\n\n**Your planning document:** `data/%s/plan.md` — read it before you touch a command.\n' "$id" >> "$brief" 2>/dev/null || true
  # a held machine sends this brief elsewhere, where data/<id>/ does not exist: the plan travels inside it
  { printf '\nIts text follows. With no `data/%s/` on your machine you were placed from another: read the plan here,\n' "$id"
    printf 'and report and ask through your sender instead of the files under `data/` and `state/`.\n\n'
    cat "$plan"; } >> "$brief" 2>/dev/null || true

  # 2) the task record (so relaunch + the tracker know it, pre-spawn)
  meta_write "$id" "id=$id" "kind=$KIND" "mode=${MODE:-scout}" "delivery=${DELIVERY:-report}" "wave=$WAVE" \
    "title=$TITLE" "scope=$SCOPE" "done=$DONE" "status=open" \
    "figure=$FIGURE" "skills=$SKILLS" "seat=$SEAT" "craft=${FIGURE:-}-${SKILLS:-}" \
    "project=${repo:-$ROOT}" "created=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  # 3) the backlog ledger
  backlog_append "$id" "$WAVE" "$KIND" "open" "${TITLE:-$id}"

  # 4) the arm — a task watcher that IS the handoff trigger (see eindri-arm.sh)
  if [ -x "$SCRIPT_DIR/eindri-arm.sh" ]; then
    mkdir -p "$DATA/$id"
    "$SCRIPT_DIR/eindri-arm.sh" "$id" >> "$DATA/$id/arm.log" 2>&1 &
    echo "armed $id (pid $! — log $DATA/$id/arm.log)"
  else
    echo "note: no eindri-arm.sh — arm falls to the spawn" >&2
  fi

  # 5) spawn (dry-run reports what would launch)
  if [ "$DRY" = 1 ]; then
    # The worktree is the Yggdrasil one the spawn door will cut (<BROKK_HOME>/.yggdrasil/<id>), never
    # the repository the errand is about — printing the repo there read as "seated in main".
    echo "dry-run: would spawn $id kind=$KIND mode=${MODE:-scout} harness=${HARNESS:-auto} backend=${BACKEND:-auto} road=${ROAD:-space} repo=${repo:-$ROOT} worktree=$(printf '%s' "${BROKK_HOME:-$ROOT}")/.yggdrasil/$id"
  elif [ -x "$SCRIPT_DIR/eindri-start.sh" ] && [ "$SCOUT" = 1 ]; then
    # a scout seats VISIBLY on the herdr road (space by default — one errand,
    # one space); tmux is the verified fallback (the herdr skill's first law)
    seat_args=(--space)
    [ -n "$FIGURE" ] && seat_args+=(--role "${FIGURE%-scout}")
    # a held machine places the errand elsewhere and still exits 0 (bin/agents/eindri-place.sh): say which happened
    local seat_out seat_rc=0 placed
    seat_out="$("$SCRIPT_DIR/eindri-start.sh" "$DATA/$id/brief.md" "${seat_args[@]}" 2>/dev/null)" || seat_rc=$?
    [ -z "$seat_out" ] || printf '%s\n' "$seat_out"
    placed="$(printf '%s\n' "$seat_out" | sed -n 's/^eindri-place: .* placed on \([^ ]*\) .*/\1/p' | tail -1)"
    if [ "$seat_rc" = 3 ]; then
      echo "note: $id waits — no machine has room — loop holds at the ledger" >&2
    elif [ "$seat_rc" != 0 ]; then
      echo "note: eindri-start could not seat $id (no herdr? tmux fallback?) — loop holds at the ledger" >&2
    elif [ -n "$placed" ]; then
      echo "placed $id on $placed — not seated here (its worker reports to the sender)"
    else
      echo "seated $id → herdr space (log $DATA/$id/arm.log)"
    fi
  elif [ -x "$SCRIPT_DIR/einherjar-spawn.sh" ]; then
    local sp=()
    [ "$SCOUT" = 1 ] && sp+=(--scout) || sp+=(--mode "$MODE")
    [ -n "$HARNESS" ] && sp+=(--harness "$HARNESS")
    [ -n "$BACKEND" ] && sp+=(--backend "$BACKEND")
    "$SCRIPT_DIR/einherjar-spawn.sh" "$id" "${repo:-$ROOT}" "${sp[@]}"
  else
    echo "note: no seat engine — loop holds at the ledger" >&2
  fi
  say "open: $id → $BACKLOG"
}

cmd_close() {
  local id="${1-}" verdict=pass note=
  [ -n "$id" ] || { echo "error: close <id>" >&2; exit 2; }
  shift || true
  while [ $# -gt 0 ]; do
    case "$1" in
      --verdict) verdict="${2-}"; shift ;;
      --verdict=*) verdict=${1#--verdict=} ;;
      --note) note="${2-}"; shift ;;
      --note=*) note=${1#--note=} ;;
      *) echo "error: unknown '$1'" >&2; exit 2 ;;
    esac
    shift
  done
  case "$verdict" in pass|return|fail) ;; *) echo "error: --verdict pass|return|fail" >&2; exit 2 ;; esac
  # The close hook: the worker's result is filed, the backlog moves to
  # review — but the VERDICT is never self-issued: only Brokk/Forseti
  # (cmd_review) writes state/<id>.review, which is the arm's handoff ack.
  mkdir -p "$DATA/$id"
  [ -n "$note" ] && printf '%s\n' "$note" > "$DATA/$id/result.md"
  mv_state=review
  backlog_set_status "$id" "$mv_state" "${note:-worker-done, awaiting verdict}"
  printf 'closed=%s\nnote=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$note" > "$STATE/$id.close"
  # The worker is done: its seat is closed only when no agent stands in it — the
  # rehearsal for the review close, and the one that frees the workspace of an
  # errand the arm is already holding for its handoff ack.
  seat_close "$id" close
  # plan 293 part 4 — the close asks whether this was the LAST errand of a batch and, if it was,
  # puts one line in the wake queue naming the finished ids and the exact gather command. The batch
  # is whatever the meta records (`mode=batch`, same `wave`); no second registry is kept.
  if grep -qx 'mode=batch' "$STATE/$id.meta" 2>/dev/null && [ -x "$ROOT/bin/forge/gather-notice.sh" ]; then
    _gn="$(bash "$ROOT/bin/forge/gather-notice.sh" "$id" 2>&1)" && [ -n "$_gn" ] && say "$_gn"
  fi
  say "closed $id → review (the verdict is Brokk/Forseti's, never the arm's)"
}

cmd_review() {
  local id="${1-}" verdict="${2-}" note=
  [ -n "$id" ] && [ -n "$verdict" ] || { echo "error: review <id> <pass|return> [--note …]" >&2; exit 2; }
  case "$verdict" in pass|return|fail) ;; *) echo "error: review pass|return|fail" >&2; exit 2 ;; esac
  shift 2 || true
  while [ $# -gt 0 ]; do case "$1" in --note) note="${2-}"; shift 2 ;; *) shift ;; esac; done
  mkdir -p "$STATE" "$DATA"
  printf 'reviewer=forseti\nverdict=%s\nnote=%s\ntime=%s\n' "$verdict" "$note" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$STATE/$id.review"
  case "$verdict" in
    pass) st=accepted ;;
    return) st=returned ;;
    fail) st=failed ;;
  esac
  backlog_set_status "$id" "$st" "forseti: $verdict $note"
  # The handoff ACK is the moment the seat is retired: the verdict is recorded, the
  # work is Brokk's, and no one is going to type into that pane again. A `return`
  # keeps the seat — the work went back to the worker.
  case "$verdict" in pass|fail) seat_close "$id" review ;; esac
  say "reviewed $id → $verdict (handoff ack — the arm retires now)"
}

cmd_steer() { # steer <id> <text...> — Brokk speaks to the worker: the data plane
  local id="${1-}"; shift || true
  [ -n "$id" ] && [ $# -gt 0 ] || { echo "error: steer <id> <text>" >&2; exit 2; }
  mkdir -p "$DATA/$id/inbox"
  local n=1; while [ -e "$DATA/$id/inbox/steer-$n.md" ]; do n=$((n+1)); done
  printf '%s\n%s\n' "# steer (Brokk → Eindri $id)" "$*" > "$DATA/$id/inbox/steer-$n.md"
  # when a herdr agent for this errand is seated, eindri-send is the live lane
  if [ -x "$ROOT/bin/agents/eindri-send.sh" ]; then
    "$ROOT/bin/agents/eindri-send.sh" "$id" "$*" >/dev/null 2>&1 && say "steer also sent live to the seated agent ($id)" || true
  fi
  say "steered $id ← steer-$n.md"
}

cmd_questions() { # questions [id] — what the workers are asking Brokk
  local queried="${1-}"
  local d found=0
  for meta in "$STATE"/*.meta; do
    [ -f "$meta" ] || continue
    local id; id=$(basename "$meta" .meta)
    [ -n "$queried" ] && [ "$queried" != "$id" ] && continue
    local qd="$DATA/$id/questions"; [ -d "$qd" ] || continue
    for q in "$qd"/q-*.md; do
      [ -f "$q" ] || continue
      found=1
      printf 'Q %s %s: %s\n' "$id" "$(basename "$q")" "$(sed 's/^#.*//' "$q" | tr '\n' ' ' | head -c 160)"
    done
    # answered ones ride answers/; unanswered stay in questions/
    for a in "$DATA/$id/answers"/a-*.md; do
      [ -f "$a" ] || continue
      found=$found
    done
  done
  [ "$found" = 1 ] || say "questions: none pending"
}

cmd_answer() { # answer <id> <q-file> <text...> — Brokk answers the worker
  local id="${1-}" q="${2-}"; shift 2 || true
  [ -n "$id" ] && [ -n "$q" ] && [ $# -gt 0 ] || { echo "error: answer <id> <q-file> <text>" >&2; exit 2; }
  mkdir -p "$DATA/$id/answers"
  local n=1; while [ -e "$DATA/$id/answers/a-$n.md" ]; do n=$((n+1)); done
  printf '%s\n%s\n' "# answer (Brokk → Eindri $id, in reply to $q)" "$*" > "$DATA/$id/answers/a-$n.md"
  say "answered $id ($q) → a-$n.md (the arm acks it to the worker)"
}

cmd_scout() { # scout <id> "<question>" [--seat X] [--figure F] [--skills ...] [--wave N] [--dry-run]
  local id="${1-}"; shift || true
  [ -n "$id" ] || { echo "error: scout <id> \"<question>\"" >&2; exit 2; }
  local q="" seat= figure= skills= wave=B dry=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --seat) seat="${2-}"; shift 2 ;;
      --figure) figure="${2-}"; shift 2 ;;
      --skills) skills="${2-}"; shift 2 ;;
      --wave) wave="${2-}"; shift 2 ;;
      --dry-run) dry=1; shift ;;
      *) q="$q $1"; shift ;;
    esac
  done
  q="$(printf '%s' "$q" | sed 's/^ //')"
  [ -n "$q" ] || { echo "error: a question is required" >&2; exit 2; }
  local args=("$id" --scout --title "SCOUT: $q" --done "a report at data/$id/report.md answering: $q")
  [ -n "$seat" ] && args+=(--seat "$seat")
  [ -n "$figure" ] && args+=(--figure "$figure")
  [ -n "$skills" ] && args+=(--skills "$skills")
  [ -n "$wave" ] && args+=(--wave "$wave")
  [ "$dry" = 1 ] && args+=(--dry-run)
  cmd_new "${args[@]}"
}

cmd_read() { # read <id> — Brokk reads a seated worker's current output
  local id="${1-}"
  [ -n "$id" ] || { echo "error: read <id>" >&2; exit 2; }
  if [ -x "$ROOT/bin/agents/eindri-control.sh" ]; then
    "$ROOT/bin/agents/eindri-control.sh" read "$id" 2>/dev/null || { echo "error: no seated agent '$id' (control plane)" >&2; exit 1; }
  else
    echo "error: no eindri-control.sh" >&2; exit 1
  fi
}

cmd_status() {
  [ -f "$BACKLOG" ] || { echo "backlog: empty — no errands yet ($BACKLOG)"; return 0; }
  cat "$BACKLOG"
  # the activity tail: what the workers are doing right now
  local d beat age now q
  now=$(date +%s)
  for meta in "$STATE"/*.meta; do
    [ -f "$meta" ] || continue
    local id; id=$(basename "$meta" .meta)
    # a fresh arm beat = a live worker under watch
    beat="$STATE/$id.beat"
    if [ -f "$beat" ]; then
      local row_st; row_st="$(grep "| $id |" "$BACKLOG" 2>/dev/null | tail -1 | awk -F'|' '{gsub(/ /,"",$4); print $4}')"
      case "$row_st" in accepted|returned|failed) continue ;; esac
      age=$((now - $(stat -c %Y "$beat" 2>/dev/null || echo 0)))
      echo "  · arming $id — beat age ${age}s $([ -f "$STATE/$id.close" ] && echo '(done → awaiting verdict)' || echo '(open)')"
    fi
  done
  cmd_questions >/dev/null 2>&1 || true
}

case "${1-}" in
  -v|-V|--version) echo "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
CMD="${1-}"; shift || true
case "$CMD" in
  new) cmd_new "$@" ;;
  scout) cmd_scout "$@" ;;
  close) cmd_close "$@" ;;
  review) cmd_review "$@" ;;
  steer) cmd_steer "$@" ;;
  read) cmd_read "$@" ;;
  questions) cmd_questions "$@" ;;
  answer) cmd_answer "$@" ;;
  status) cmd_status "$@" ;;
  *) echo "error: unknown command '$CMD'" >&2; exit 2 ;;
esac