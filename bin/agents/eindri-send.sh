#!/usr/bin/env bash
# eindri-send.sh — the DATA plane: hand a seated worker one attributed line, safely.
#
#   bin/agents/eindri-send.sh [--from "<who>"] [--machine <name>] [--wait <seconds>] \
#                             <pane>|<errand-id>|<machine>:<pane> "<text>"
#   bin/agents/eindri-send.sh --resolve <pane>|<errand-id>     # which pane does this mean?
#
# A target is a PANE, or the ID of an errand whose seat is recorded (`state/<id>.meta`,
# `seat_pane=`); an id is resolved to its pane before anything is typed (2026-11-20).
#
# The agent reads it as a new turn (herdr steers the running agent); the reply is read with
# `herdr agent read`. This is how the helm talks to a worker, and plan 293 part 5 makes three
# rules part of the door instead of three paragraphs in a runbook:
#
#   LOOK BEFORE YOU TYPE. `herdr agent prompt` APPENDS to whatever stands in the box and no
#   verb clears it, so a brief typed blindly lands inside the operator's half-written sentence
#   (measured 2026-11-14: a wrong brief, a stop, and the runbook gained a paragraph). The door
#   reads the box with bin/seat/herdr-editor.py and REFUSES when it holds text. It never
#   clears it — the words in a box may be the Allfather's.
#
#   A FULL BOX IS NOT ALWAYS THE HOLDER'S (judge of PR #1038, 2026-12-11). The one exception to that
#   refusal is the arm holder's own pane: its wake queue (bin/voice/rodd-arm.sh tell) is a second road,
#   and the line still arrives although the box keeps its words. The queue is the ARM HOLDER's wire and
#   nothing else's — a line queued for a worker lands in the holder's queue, which is how a question came
#   to be marked answered that the worker never heard — so the queue is used ONLY when the target pane is
#   the arm holder's (asked of bin/fleet/arm-holder-pane.sh) and never for a pane on another machine,
#   whose queue belongs to that machine's arm. Any other full box stays a plain refusal (exit 3).
#
#   A SEND IS NOT A LANDING. A prompt that arrives before the agent is ready is lost silently,
#   so the door waits (default 20s) and then asks THREE witnesses, in order: `herdr agent get`,
#   the screen, and the box itself. 2026-11-14: three new workers read `idle` while their screens
#   showed a spinner, so the helm resent and each got two briefs — the screen is read before any
#   resend. And a prompt sent while the harness is still starting can sit TYPED in the box with
#   no spinner and an `idle` status, so the box is read too: text there means "press Enter, never
#   retype"; an empty box means the line was lost and it is sent once more; an unreadable box
#   means neither, because a duplicate costs more than a retry. A spinner or `Working` on the
#   screen counts as landed.
#
#   SPEAK THE FAR SIDE'S VERBS. On another machine the road is ssh plus ITS herdr. 0.9.x has
#   `agent prompt`; 0.7.x has `agent send` and needs `pane send-keys <pane> Enter` to submit.
#   Which one it is, is PROBED from `herdr agent --help` (never from a version table): measured
#   on both shapes 2026-11-14. Machine names resolve through the home's fleet registry
#   (hodd/data/fleet.json → user@tailnet); an unknown name is refused, never guessed.
#
# Every line is stamped with where it came from by bin/agents/msg-origin.sh. --from, or
# YMIR_MSG_FROM, names the sender; --from "" is not a way to strip the stamp (YMIR_MSG_STAMP=0
# is, and it exists for tests and for a caller that already stamped).
#
# THE ROAD BACK. Every stamped line that is sent is also noted on the receiving machine
# (<state>/replies/inbox/<pane>), so `bin/agents/reply.sh "<text>"` in that pane knows whom to answer.
# A line that is a reply ("[reply from …") is never sent a second copy: a duplicate answer wakes the
# sender twice, so once it is sent the door ends 0.
# A line an AGENT sends by hand is noted for the sending pane too (reply.sh --sent), so its turn-end hook does not
# send the same target a second answer.
#
# Report (TOON, one row). `target` is what the caller named (a pane, an errand id, a machine:pane);
# `pane` is where the words actually went. `road` is the verb the far side has (`prompt` or `send`), or
# `wake-queue` when the box was full and the line went by the ARM HOLDER's queue instead. `sent` says
# whether the words reached the target by that road (`yes`/`none`), and `state` is what the far side
# reports afterwards — `working`, `queued` (the wake-queue road), or `unknown` when it cannot be read.
# `resent` is `no` (nothing was needed), `copy` (the line was lost and
# was sent once more), `enter` (the words stood in the box unsent, so Enter was pressed) or
# `none` (the box could not be read, so nothing was done):
#   eindri-send[1]{target,machine,pane,editor,road,sent,state,resent}:
#     "<pane>","this machine","<pane>","empty","prompt","working","no"
#   eindri-send[1]{target,machine,pane,editor,road,sent,state,resent}:
#     "<holder-pane>","this machine","<holder-pane>","text","wake-queue","yes","queued","no"
#
# Exit: 0 delivered — typed into the pane, or (the arm holder's own pane only) handed to its wake queue
#       2 usage · 3 refused — the box holds text and that pane is not the arm holder's (a worker's box, or
#       any pane on another machine), or no agent stands there · 4 the send itself failed
#       5 sent, but the worker never showed it was working.

# card:
#   id: pane-send
#   does: type a signed line into an agent's pane
#   when: brief a worker pane; type into an agent pane
#   run: bin/agents/eindri-send.sh <pane> "<line>"
#   effect: write
#   test: bin/agents/tests/test_eindri_send.sh
# end card
set -u
SELF="$(basename "$0")"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=bin/agents/msg-origin.sh
. "$ROOT/bin/agents/msg-origin.sh"

die() { printf '%s: %s\n' "$SELF" "$*" >&2; exit "${2:-2}"; }
have() { command -v "$1" >/dev/null 2>&1; }

MACHINE=""; WAIT="${EINDRI_SEND_WAIT:-20}"; RESEND=1; RESOLVE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --from)    export YMIR_MSG_FROM="${2-}"; shift 2 ;;
    --machine) MACHINE="${2-}"; shift 2 ;;
    --wait)    WAIT="${2-}"; shift 2 ;;
    --once)    RESEND=0; shift ;;
    --resolve) RESOLVE=1; shift ;;
    -h|--help) sed -n '2,72p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
TARGET="${1-}"; shift || true; TEXT="${*:-}"

# --- where the words go, and where an ERRAND's record lives ---------------------------
# The fleet registry is the only source of machine names (never a table here). It is read at
# run time, and a machine that is not in it is refused by name.
HOME_DIR=""
# shellcheck source=bin/vault/hoard-lib.sh
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
have ymir_home_root && ymir_home_root HOME_DIR 2>/dev/null
REG="${YMIR_FLEET_REGISTRY:-${HOME_DIR:-}/hodd/data/fleet.json}"

# --- an errand is not a pane: read the seat it recorded --------------------------------
# 2026-11-20: `eindri-send.sh <errand-id> "…"` was refused with "no agent stands in <id>"
# (herdr: agent_not_found) while the pane that held the working agent stood in the errand's own
# record — `state/<id>.meta`, `seat_pane=w1D:p1`. The errand's NAME is not an address; the record
# is. So the door asks the record before it refuses, and speaks to the pane the record names. The
# state dirs are read in the order every other door uses (BROKK_HELM_STATE → BROKK_STATE_OVERRIDE
# → the home's state/ → the old in-tree state/), so a seat whose home moved is still found.
errand_pane() {  # <errand-id> -> its recorded pane, or nothing
  local id="$1" d f p
  case "$id" in ''|*/*|*:*) return 1 ;; esac
  for d in "${BROKK_HELM_STATE:-}" "${BROKK_STATE_OVERRIDE:-}" "${HOME_DIR:+$HOME_DIR/state}" "$ROOT/state"; do
    [ -n "$d" ] && [ -f "$d/$id.meta" ] || continue
    f="$d/$id.meta"
    p="$(sed -n 's/^seat_pane=//p' "$f" 2>/dev/null | head -1)"
    [ -n "$p" ] || p="$(sed -n 's/^window=//p' "$f" 2>/dev/null | head -1)"
    [ -n "$p" ] && { printf '%s' "$p"; return 0; }
  done
  return 1
}

# `--resolve` answers the question with no herdr, no send and no stamp: which pane does this
# target mean? It is the door a caller (and this errand's test) asks before typing.
if [ "$RESOLVE" = 1 ]; then
  [ -n "$TARGET" ] || die "usage: $SELF --resolve <errand-id|pane>" 2
  if rec="$(errand_pane "$TARGET")"; then
    printf 'eindri-send[1]{target,pane,source}:\n  "%s","%s","state/%s.meta"\n' "$TARGET" "$rec" "$TARGET"
  else
    printf 'eindri-send[1]{target,pane,source}:\n  "%s","%s","no errand record — used as a pane"\n' "$TARGET" "$TARGET"
  fi
  exit 0
fi

[ -n "$TARGET" ] && [ -n "$TEXT" ] || die "usage: $SELF [--machine <name>] <pane>|<errand-id>|<machine>:<pane> \"<text>\""
case "$TEXT" in *$'\e'*|*$'\r'*) die "refusing text with control sequences — a brief is plain text, the pane is a terminal" ;; esac
[ "${YMIR_MSG_STAMP:-1}" = 0 ] || TEXT="$(msg_stamp "$TEXT")"
# RÖDD IS HIS VOICE, AND A STAMP IS ONLY TEXT (2026-12-14): a stamp that claims her is kept only when the voice
# seat's proof (YMIR_VOICE_PROOF, bin/voice/voice_word.py) covers the line. Without it, the pane reads an agent.
VOICE_BODY=""
case "$TEXT" in
  '[from '*'] '*)
    _who="${TEXT#\[from }"; _who="${_who%%\]*}"; _body="${TEXT#*\] }"
    if python3 "$ROOT/bin/voice/voice_word.py" claims "$_who" 2>/dev/null; then
      if [ -n "${YMIR_VOICE_PROOF:-}" ] && python3 "$ROOT/bin/voice/voice_word.py" accept "$YMIR_VOICE_PROOF" "$_body" pane 2>/dev/null; then
        VOICE_BODY="$_body"
      else
        TEXT="[from agent unproven (claimed the voice, no proof) · $(hostname -s 2>/dev/null || uname -n)] $_body"
      fi
    fi ;;
esac
[ -n "$VOICE_BODY" ] || TEXT="${TEXT//\[from the Allfather, by voice/[quoted: the Allfather, by voice}"

fleet_machines() {  # one name per line
  [ -r "$REG" ] || return 0
  python3 - "$REG" <<'PY' 2>/dev/null
import json, sys
try:
    hosts = (json.load(open(sys.argv[1], encoding='utf-8')).get('hosts') or {})
except Exception:
    raise SystemExit(0)
for name in hosts:
    print(name)
PY
}

road_of() {  # <machine> → user@host, or nothing
  [ -r "$REG" ] || return 0
  python3 - "$REG" "$1" <<'PY' 2>/dev/null
import json, sys
try:
    h = (json.load(open(sys.argv[1], encoding='utf-8')).get('hosts') or {}).get(sys.argv[2]) or {}
except Exception:
    raise SystemExit(0)
user, host = h.get('user'), h.get('tailnet')
if user and host:
    print(f'{user}@{host}')
PY
}

is_machine() { fleet_machines | grep -qx -- "$1"; }

ME="$(hostname -s 2>/dev/null || uname -n)"
PANE="$TARGET"
if [ -z "$MACHINE" ]; then
  # `<machine>:<pane>` — a pane id carries ONE colon (w39:p1V); a road carries two or more,
  # so the split is unambiguous and the prefix must be a real machine (probed, not assumed).
  case "$TARGET" in
    *:*:*)
      prefix="${TARGET%%:*}"
      if is_machine "$prefix"; then MACHINE="$prefix"; PANE="${TARGET#*:}"
      else die "no road to '$prefix' — not a machine in the fleet registry (a pane id has one colon; '<machine>:<pane>' names a machine that exists)" 2; fi ;;
  esac
fi
if [ -n "$MACHINE" ] && ! is_machine "$MACHINE"; then
  die "no road to '$MACHINE' — the fleet registry names no such machine" 2
fi
REMOTE=0
if [ -n "$MACHINE" ] && [ "$MACHINE" != "$ME" ]; then
  REMOTE=1
  DEST="$(road_of "$MACHINE")"
  [ -n "$DEST" ] || die "no road to '$MACHINE' — the registry carries no user and tailnet name for it" 2
  have ssh || die "ssh not found — a road to another machine rides ssh"
fi

# herdr on the far side may need a login shell to be on PATH (measured 2026-11-14: the heart
# carries herdr in ~/.local/bin and a non-interactive ssh does not see it).
far() {  # far <command string> — run it on the far side, or here
  if [ "$REMOTE" = 1 ]; then
    # The command string travels as ONE shell word to the far shell: single-quoted, with the
    # quote itself escaped. Without this, `bash -lc herdr agent prompt …` hands bash only
    # `herdr` as its command (measured: the heart answered "no such file herdr agent").
    local q; q="$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
    ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new "$DEST" "bash -lc '$q'" 2>&1
  else
    bash -c "$1" 2>&1
  fi
}

# --- the probe: which send verb does this herdr have? ---------------------------------
# Asked of the herdr itself (`agent --help`), because a version table is a guess wearing a
# number. 0.9.x lists `prompt`; 0.7.x lists `send`.
VERBS="$(far 'herdr agent --help')"
ROAD=""
case "$VERBS" in
  *"prompt"*) ROAD=prompt ;;
esac
if [ -z "$ROAD" ]; then
  case "$VERBS" in *"send"*) ROAD=send ;; esac
fi
[ -n "$ROAD" ] || die "cannot find a way to speak to a pane there — 'herdr agent --help' names neither prompt nor send" 4
unset VERBS

# --- an agent must stand there ------------------------------------------------------
# The record is asked BEFORE the refusal: an errand id is resolved to the pane its own meta names,
# so `eindri-send.sh <errand-id> "…"` speaks to the seat the errand actually holds (2026-11-20).
agent_here() {  # <pane> — herdr knows an agent in it
  case "$(far "herdr agent get $(printf '%q' "$1")")" in
    *'"agent_status"'*) return 0 ;;
  esac
  return 1
}
if ! agent_here "$PANE"; then
  if rec="$(errand_pane "$PANE")" && [ -n "$rec" ] && agent_here "$rec"; then
    printf '%s: %s is an errand, not a pane — its seat is %s (state/%s.meta)\n' "$SELF" "$PANE" "$rec" "$PANE" >&2
    PANE="$rec"
  fi
fi
AGENT_JSON="$(far "herdr agent get $(printf '%q' "$PANE")")"
case "$AGENT_JSON" in
  *'"agent_status"'*) ;;
  *) die "no agent stands in $PANE — refusing to type into a bare terminal (herdr said: $(printf '%s' "$AGENT_JSON" | head -1 | cut -c1-120))" 3 ;;
esac

# --- the box, read once now and again after the send --------------------------------
# <verdict> TAB <what the box holds>. One reader for both roads: a far pane's tail is read
# there and judged here, so the door can never judge two boxes by two rules.
box() {
  if [ "$REMOTE" = 1 ]; then
    far "herdr pane read $(printf '%q' "$PANE") --lines 40 --format ansi" | python3 "$ROOT/bin/seat/herdr-editor.py" --stdin
  else
    python3 "$ROOT/bin/seat/herdr-editor.py" "$PANE" 2>&1
  fi
}
row_of_box() { sed -n '2p' | cut -d'"' -f4; }
draft_of_box() { sed -n '2p' | cut -d'"' -f6; }

# --- is this pane the arm holder's? -------------------------------------------------
# THE QUEUE BELONGS TO THE HOLDER, SO IT IS ONLY THE HOLDER'S PANE THAT MAY USE IT (judge of PR #1038).
# The answer is asked of the machine through bin/fleet/arm-holder-pane.sh — the one owner of it, the same
# door bin/agents/reply.py asks — and it is asked ONLY when a box is full. `EINDRI_SEND_HOLDER` names another
# door for a test (the answer is still the door's, never the door's caller's). A door that cannot answer
# (no herdr, no provable pane) falls back to the arm's own note, $STATE/.arm.pane, and an empty answer means
# "not the holder's pane" — never "yes".
#
# A `not-found` FROM THE DOOR IS AN ANSWER (judge of PR #1038, third round): the door ran, proved no agent pane
# holds the arm, and the note may be stale, so the note is read only when the door is missing or said nothing.
holder_pane() {
  local door="${EINDRI_SEND_HOLDER:-$ROOT/bin/fleet/arm-holder-pane.sh}" out=""
  if [ -x "$door" ]; then
    out="$(timeout 80 bash "$door" 2>/dev/null)" || true
  fi
  out="$(printf '%s' "$out" | head -1 | tr -dc '[:alnum:]:._-')"
  case "$out" in
    not-found) return 0 ;;
    '') out="$(_helm_pane)" ;;
  esac
  printf '%s' "$out"
}

EDITOR="$(box)"
VERDICT="$(printf '%s' "$EDITOR" | row_of_box)"; VERDICT="${VERDICT:-unknown}"
DRAFT="$(printf '%s' "$EDITOR" | draft_of_box)"
if [ "$VERDICT" = text ]; then
  # THE QUEUE REACHES THE HOLDER, NOT WHATEVER PANE WE WANTED (judge of PR #1038, 2026-12-11). A worker's, a
  # stall's or an answer's line queued here landed in the HOLDER's queue while the caller read the door's 0 as
  # "typed in that pane" — which is how bin/agents/eindri-answer.sh came to mark a question answered that the
  # worker never heard. So the queue is taken ONLY when the full box is the arm holder's own, and never for a
  # pane on another machine (that queue is that machine's arm, and this door speaks for this one).
  printf '%s: REFUSED to touch the box — the input box of %s already holds someone'"'"'s text.\n' "$SELF" "$PANE" >&2
  printf '  it reads: "%s"\n' "$DRAFT" >&2
  printf '  nothing was sent and nothing was cleared: those words may be the Allfather'"'"'s.\n' >&2
  if [ "$REMOTE" = 1 ]; then
    printf '  and %s stands on %s: the wake queue here is THIS machine'"'"'s arm, not that one'"'"'s — nothing was queued.\n' \
      "$PANE" "$MACHINE" >&2
    printf '  clear or send the box in that pane itself, then call again.\n' >&2
    exit 3
  fi
  _holder="$(holder_pane)"
  if [ -z "$_holder" ] || [ "$_holder" != "$PANE" ]; then
    printf '  and %s is not the arm holder'"'"'s pane%s — the wake queue reaches only the holder, so nothing was queued.\n' \
      "$PANE" "$([ -z "$_holder" ] && printf ' (it could not be resolved)')" >&2
    printf '  clear or send the box in the pane itself, then call again.\n' >&2
    exit 3
  fi
  _arm="${EINDRI_SEND_ARM:-$ROOT/bin/voice/rodd-arm.sh}"
  # A proven line of Rödd's keeps its proof on this road too: the queue carries her words alone, as signed.
  if [ -n "$VOICE_BODY" ]; then
    _qargs=(--proof "$YMIR_VOICE_PROOF" "$VOICE_BODY")
  else
    _qargs=(--from "$SELF" "[for $PANE — its input box was full, so this came by the wake queue] $TEXT")
  fi
  if [ -x "$_arm" ] && _q="$(timeout 30 bash "$_arm" tell "${_qargs[@]}" 2>&1)"; then
    printf '%s: delivered by the arm holder'"'"'s wake queue instead (the box keeps its words).\n' "$SELF" >&2
    printf '%s\n' "$_q" >&2
    # target is what the CALLER named; `pane` is the holder's pane the line was meant for.
    printf 'eindri-send[1]{target,machine,pane,editor,road,sent,state,resent}:\n'
    printf '  "%s","%s","%s","text","wake-queue","yes","queued","no"\n' "$TARGET" "${MACHINE:-this machine}" "$PANE"
    exit 0
  fi
  printf '  the wake queue did not take it either — clear or send the box in the pane itself, then call again.\n' >&2
  exit 3
fi

# --- send ---------------------------------------------------------------------------
send_once() {
  local p q
  p="$(printf '%q' "$PANE")"; q="$(printf '%q' "$TEXT")"
  case "$ROAD" in
    prompt) far "herdr agent prompt $p $q" >/dev/null ;;
    send)   far "herdr agent send $p $q" >/dev/null && far "herdr pane send-keys $p Enter" >/dev/null ;;
  esac
}

status_of() {
  local j; j="$(far "herdr agent get $(printf '%q' "$PANE")")"
  printf '%s' "$j" | python3 -c 'import json,sys,re
raw=sys.stdin.read()
m=re.search(r"\{.*\}", raw, re.S)
try: d=json.loads(m.group(0)) if m else {}
except Exception: d={}
a=((d.get("result") or {}).get("agent") or {})
print(a.get("agent_status") or "unknown")' 2>/dev/null
}

# The screen is the second witness: `agent get` lags it (2026-11-14, three workers).
screen_busy() {
  far "herdr pane read $(printf '%q' "$PANE") --lines 12" | grep -qE '⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏|Working|queued|esc to interrupt'
}

# A TYPED BRIEF IS NOT A SENT ONE (measured by the helm, 2026-11-14). A prompt that arrives
# while pi is still starting can sit in the editor, visible above the footer, with no spinner
# and an `idle` status — typed, never submitted. So when the status is not `working` and the
# screen is quiet, the door asks the BOX before it asks for a second copy:
#   the box holds text  → our words are there, unsent: press Enter, never retype;
#   the box is empty    → the line was lost: send it once more;
#   the box is unreadable → neither, because a duplicate costs more than a retry: say so.
submit_key() { far "herdr pane send-keys $(printf '%q' "$PANE") Enter" >/dev/null; }

SENT=0; RESENT=no; STATE=""
send_once || die "the send failed — the far side refused it" 4
SENT=1
# RECORD THE WORD (2026-11-14, plan 275 item 8, carried in from main): the send is written to the
# fleet message log so Hlidskjalf's A2A panel shows the herdr traffic between agents. `from` is the
# stamp's own origin, so the log and the pane can never disagree. A send that failed writes nothing,
# and a log that cannot be written never fails the send — the message matters more than its record.
case "$TEXT" in
  '[from '*'] '*|'[reply from '*'] '*)
    far "d=\"\${YMIR_REPLY_STATE:-\${XDG_STATE_HOME:-\$HOME/.local/state}/ymir/replies}/inbox\"; mkdir -p \"\$d\" && printf '%s\\n' $(printf '%q' "$TEXT") > \"\$d\"/$(printf '%q' "$PANE")" >/dev/null 2>&1 || true ;;
esac
case "$TEXT" in
  '[reply from '*'] '*) _from="${TEXT#\[reply from }"; _from="${_from%%\]*}"; _text="${TEXT#*\] }" ;;
  '[from '*'] '*) _from="${TEXT#\[from }"; _from="${_from%%\]*}"; _text="${TEXT#*\] }" ;;
  *) _from="$(msg_origin)"; _text="$TEXT" ;;
esac
# The `pane` column is the DESTINATION — the pane the word landed in. A named target that is not a
# pane id has no known destination pane, and the sender's own pane is NOT a stand-in for it.
case "$PANE" in
  w[0-9]*:p[0-9]*) _pane="$PANE" ;;
  *) _pane="" ;;
esac
"$ROOT/bin/agents/msg-log.sh" record --from "$_from" --to "$TARGET" --pane "$_pane" "$_text" 2>/dev/null || true
# Answered by hand: only an agent's own line counts — never a script's, and never reply.sh's (it notes its own).
case "$TEXT" in
  '[from agent '*) bash "$ROOT/bin/agents/reply.sh" --sent "${MACHINE:-$ME}" "$PANE" >/dev/null 2>&1 || true ;;
esac
sleep "$WAIT" 2>/dev/null || true
STATE="$(status_of)"
if [ "$STATE" != working ] && [ "$RESEND" = 1 ] && ! screen_busy; then
  AFTER="$(box)"; AVERDICT="$(printf '%s' "$AFTER" | row_of_box)"; AVERDICT="${AVERDICT:-unknown}"
  case "$AVERDICT" in
    text)
      submit_key || die "the Enter key was refused — the line stands in the box, unsent" 4
      RESENT=enter ;;
    empty|suggestion)
      case "$TEXT" in '[reply from '*) RESENT=none ;; *)
      send_once || die "the resend failed — the far side refused it" 4
      RESENT=copy ;;
      esac ;;
    *)
      RESENT=none ;;
  esac
  sleep "$WAIT" 2>/dev/null || true
  STATE="$(status_of)"
fi

printf 'eindri-send[1]{target,machine,pane,editor,road,sent,state,resent}:\n'
printf '  "%s","%s","%s","%s","%s","%s","%s","%s"\n' \
  "$TARGET" "${MACHINE:-this machine}" "$PANE" "$VERDICT" "$ROAD" \
  "$([ "$SENT" = 1 ] && printf sent || printf none)" "$STATE" "$RESENT"
if [ "$VERDICT" = unknown ]; then
  printf 'help: the input box of %s could not be read, so it may not have been empty — check the pane\n' "$PANE" >&2
fi
[ "$STATE" = working ] && exit 0
case "$TEXT" in '[reply from '*) exit 0 ;; esac
case "$RESENT" in
  enter) printf '%s: the brief stood in %s unsent, so Enter was pressed — it has not read `working` yet\n' "$SELF" "$PANE" >&2 ;;
  copy)  printf '%s: the line was lost, so it was sent once more — %s still does not read `working`\n' "$SELF" "$PANE" >&2 ;;
  none)  printf '%s: %s does not read `working`, the screen is quiet and the box could not be read — nothing was re-sent, read the pane\n' "$SELF" "$PANE" >&2 ;;
     *)  printf '%s: sent, but %s does not read `working` — it may not have taken the line\n' "$SELF" "$PANE" >&2 ;;
esac
exit 5
