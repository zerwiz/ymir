#!/usr/bin/env bash
# rodd-arm.sh — Rödd knocks on the arm, and hears the answer.
#
# Rödd (the voice, apps/rodd) drives its OWN pi session, so it can act in the world but cannot
# reach the session that HOLDS THE ARM — the one that drains wakes, dispatches errands and
# answers. This is the door for both halves of that conversation (plan 223):
#
#   who           resolve the arm lease: holder pid, gen, mode, role, state dir, heartbeat age
#   tell [--from <name>] <text>   append a wake of kind `signal` into the state dir the LEASE names
#   tell --to rodd [--from <name>] <text>   a line FOR Rödd: into her room, where her watcher wakes her
#   hear [n]      read the arm's replies from <state>/rodd/room.jsonl, and advance the cursor
#   hold          take a vacant helm for Rödd and announce the handover (never steals)
#   release       give the helm back and announce it (never steals)
#
# THE LEASE IS THE AUTHORITY, NEVER A PATH. Two state shelves exist on some seats, and only the
# one named in `.arm.lease` (`state=`) is drained by the arm. So every verb resolves the lease
# first, and a missing, dead or stale lease makes the door say `no arm is held` and exit 3 —
# a voice that hands a message to nobody and says "sent" is the false green this house keeps
# paying for (2026-11-05, plan 188 §14-16).
#
# ONE WRITER PER FILE. The door appends to the wake queue (the house's own durable wire, written
# under its own lock) and to its own cursor file; it writes the room only for `tell --to rodd`
# (one appended line, a message for her). The arm writes
# `<state>/rodd/room.jsonl` — one JSON object per line, `{"ts","from","text"}` — and Rödd only
# reads it. Reading advances a byte cursor; the room is never truncated, so a reply is never
# destroyed by being heard.
#
# Usage:
#   rodd-arm.sh who                 who holds the arm, and is the heartbeat fresh
#   rodd-arm.sh tell <text>         hand the arm holder a message (refuses with no arm held). Only the voice seat's
#                                   --proof (bin/voice/voice_word.py) makes it a line of Rödd's, the operator's word
#   rodd-arm.sh hear [n]            print unread replies (default 20, `all` for every one)
#   rodd-arm.sh room                where the room is, and how many replies it holds
#   rodd-arm.sh hold                take a vacant helm for Rödd (refuses a live holder)
#   rodd-arm.sh release             give the helm back (refuses if another session holds it)
#   rodd-arm.sh --check             the one-line verdict, for a health surface
#   rodd-arm.sh --self-test         prove the door against a synthetic lease in a temp state
#
# Env (all optional):
#   RODD_ARM_LEASE                   the lease file (default: <state>/.arm.lease)
#   YMIR_STATE_DIR                   the state root (default: <home>/state, via hoard-lib.sh)
#   BROKK_WATCH_HEARTBEAT_STALE_SECONDS  heartbeat age that means "not held" (default 60,
#                                    the watcher's own threshold — one number, not two)
#
# Exit: 0 ran · 3 no arm is held · 2 usage · 1 the door itself failed.

# card:
#   id: arm-tell
#   name: Rödd
#   does: hand a report to the arm holder's wake queue, or ask who holds the arm
#   when: report to the helm; who holds the arm; wake the arm holder; wake queue
#   run: bin/voice/rodd-arm.sh tell --from "<who>" "<line>"
#   effect: write
#   test: bin/voice/tests/test_rodd_arm.sh
# end card
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"

STATE_DOOR="$ROOT/bin/records/ymir-state.sh"
HOARD_LIB="$ROOT/bin/vault/hoard-lib.sh"
STALE_AFTER="${BROKK_WATCH_HEARTBEAT_STALE_SECONDS:-60}"
DEFAULT_SHOW=20

usage() { sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
# Every sentence a person reads begins with Sol's stamp (plan 272, fault 4).
_RA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -r "$_RA_DIR/../time/sol-lib.sh" ]; then . "$_RA_DIR/../time/sol-lib.sh"; else sol_line() { date '+%Y-%m-%d %H:%M %Z'; }; fi
die()   { printf '%s — rodd-arm: %s\n' "$(sol_line)" "$*" >&2; exit 1; }
refuse(){ printf '%s — rodd-arm: %s\n' "$(sol_line)" "$*" >&2; exit 3; }
now()   { date +%s; }
# one readable line: the queue is tab-separated, so a tab or a newline in a spoken
# message would break the record. Flatten, then squeeze, then trim — never mangle words.
flatten(){ printf '%s' "$1" | tr '\t\r\n' '   ' | tr -s ' ' | sed 's/^ *//; s/ *$//'; }

# The two roots are the home's business (Rule 07): asked of the one resolver, never restated.
resolve_roots() {
  [ -r "$HOARD_LIB" ] || die "the home resolver is missing ($HOARD_LIB) — no state dir can be named"
  # shellcheck source=../vault/hoard-lib.sh
  . "$HOARD_LIB"
  hoard_state_dir STATE_ROOT || die "the home resolver could not name a state dir"
  LEASE="${RODD_ARM_LEASE:-$STATE_ROOT/.arm.lease}"
}

lease_field() {  # <file> <field>
  sed -nE "s/(^|.* )$2=([^ ]*).*/\2/p" "$1" 2>/dev/null | head -1
}

# /proc field 22 (starttime) — the identity that makes PID reuse a mismatch. Empty where
# /proc does not answer (a non-Linux seat): the probe then falls back to the pid alone.
pid_starttime() {  # <pid>
  [ -r "/proc/$1/stat" ] || return 0
  sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | awk '{print $20}'
}

# arm_probe — resolve the lease and decide whether an arm is HELD.
# Sets: LEASE PID GEN MODE SESSION LIVESTATE HEARTBEAT AGE QUEUE ROOM; ARM_WHY on failure.
# Returns 0 held · 1 not held.
arm_probe() {
  ARM_WHY=""
  PID=""; GEN=""; MODE=""; ROLE=""; SESSION=""; LIVESTATE=""; HEARTBEAT=""; AGE=""; QUEUE=""; ROOM=""
  resolve_roots
  if [ ! -r "$LEASE" ]; then
    ARM_WHY="there is no arm lease at $LEASE — nobody is holding the arm"
    return 1
  fi
  PID="$(lease_field "$LEASE" pid)"
  GEN="$(lease_field "$LEASE" gen)"
  MODE="$(lease_field "$LEASE" mode)"
  ROLE="$(lease_field "$LEASE" role)"; [ -n "$ROLE" ] || ROLE=unknown
  SESSION="$(lease_field "$LEASE" session)"
  HEARTBEAT="$(lease_field "$LEASE" heartbeat)"
  LIVESTATE="$(lease_field "$LEASE" state)"

  case "$PID" in
    ''|*[!0-9]*) ARM_WHY="the lease names no pid — a lease without a holder is not an arm"; return 1 ;;
  esac
  kill -0 "$PID" 2>/dev/null || {
    ARM_WHY="the lease names pid $PID, which is not a live process"; return 1; }

  local recorded cur
  recorded="$(lease_field "$LEASE" starttime)"
  cur="$(pid_starttime "$PID")"
  if [ -n "$recorded" ] && [ -n "$cur" ] && [ "$cur" != "$recorded" ]; then
    ARM_WHY="pid $PID is live but it is a DIFFERENT process (starttime $cur, lease says $recorded) — the lease is a leftover"
    return 1
  fi

  case "$HEARTBEAT" in
    ''|*[!0-9]*) ARM_WHY="the lease carries no heartbeat — freshness cannot be proved"; return 1 ;;
  esac
  local t; t="$(now)"
  AGE=$(( t - HEARTBEAT ))
  [ "$AGE" -ge 0 ] || AGE=0
  if [ "$AGE" -gt "$STALE_AFTER" ]; then
    ARM_WHY="the lease's heartbeat is ${AGE}s old (over ${STALE_AFTER}s) — the arm has stopped beating"
    return 1
  fi

  # NEVER invent the state dir: it is the lease's own `state=`, and it must exist.
  if [ -z "$LIVESTATE" ] || [ ! -d "$LIVESTATE" ]; then
    ARM_WHY="the lease names state '$LIVESTATE', which is not a directory — the queue path cannot be resolved from it"
    return 1
  fi
  QUEUE="$LIVESTATE/.wake-queue"
  ROOM="$LIVESTATE/rodd/room.jsonl"
  return 0
}

held_or_refuse() {
  arm_probe && return 0
  refuse "no arm is held — $ARM_WHY. Nothing was handed over and nothing was written."
}

# ── who ────────────────────────────────────────────────────────────────────────
# ONE row answers everything the Allfather asked of the record (plans 254 B1b/B1c ·
# 257 H8): seat · role · charter · host · fleetrole · fleet · pin · behind · gen ·
# pid · heartbeat age — plus the state dir, queue and room the lease names. The row
# itself is owned by bin/seat/helm-identity.sh, so the arm door, the lock door and
# the digest can never print three different answers to one question.
HELM_DOOR="$ROOT/bin/seat/helm-identity.sh"
cmd_who() {
  if ! arm_probe; then
    printf 'no arm is held\n'
    printf 'rodd-arm: %s\n' "$ARM_WHY" >&2
    return 3
  fi
  if [ -x "$HELM_DOOR" ]; then
    bash "$HELM_DOOR" --lease "$LEASE"
    return 0
  fi
  printf 'rodd-arm[1]{verb,holder_pid,gen,mode,role,session,state_dir,heartbeat_age_s,stale_after_s,queue,room}:\n'
  printf '  "who","%s","%s","%s","%s","%s","%s","%s","%s","%s","%s"\n' \
    "$PID" "${GEN:-unknown}" "${MODE:-unknown}" "${ROLE:-unknown}" "${SESSION:-none}" \
    "$LIVESTATE" "$AGE" "$STALE_AFTER" "$QUEUE" "$ROOM"
  return 0
}

# ── tell ───────────────────────────────────────────────────────────────────────
# The key is `rodd-<epoch>`; a second message inside the same second must not reuse it, so
# the queued keys are read through the SAME door that writes them and a suffix is added.
unique_key() {  # <epoch>
  local base="rodd-$1" keys k n=1
  keys="$("$STATE_DOOR" queue keys signal --queue "$QUEUE" 2>/dev/null)" || keys=""
  case "$(printf '%s\n' "$keys" | grep -Fx "$base" | head -1)" in
    "$base") : ;;
    *) printf '%s' "$base"; return 0 ;;
  esac
  while :; do
    n=$((n + 1))
    k="$base-$n"
    printf '%s\n' "$keys" | grep -Fxq "$k" || { printf '%s' "$k"; return 0; }
  done
}

# THE CLASS OF A TELL (plan 328). A person speaking — Rödd, the operator, the mail desk,
# Telegram, another seat's voice — is `voice`, and the drain presents it before everything
# else. An errand speaking through the arm (`--from "agent <id>"`, `--from eindri …`, a pane
# id) is machinery: `ask` when it carries a question or a needs-decision, else `report`.
tell_class() {  # <from> <text>
  local from="$1" text="$2"
  case "$from" in
    agent\ *|eindri\ *|Eindri\ *|script\ *|w[A-Za-z0-9]*-p[0-9]*|w[A-Za-z0-9]*:p[0-9]*)
      case "$text" in
        *QUESTION*|*needs-decision*|*blocked:*) printf 'ask' ;;
        *) printf 'report' ;;
      esac ;;
    *) printf 'voice' ;;
  esac
}

cmd_tell() {
  # --from <name> names the sender (an Eindri, another seat); RODD_FROM does the same from the environment.
  # With neither, the sender is what the caller really is (msg-origin.sh): a line is Rödd's only with her
  # seat's --proof, never because nobody said otherwise (2026-12-14: Rödd is his voice).
  local from="${RODD_FROM:-}" wclass="${RODD_CLASS:-}" proof="" proven=0
  local word="$SCRIPT_DIR/voice_word.py" to=""
  # --class voice|ask|report names the line's class outright (plan 328); --from and --class
  # may come in either order.
  while :; do
    case "${1:-}" in
      --from)
        [ -n "${2:-}" ] || die 'tell --from needs a name: rodd-arm.sh tell --from w4F-p1 "..."'
        from="$2"; shift 2 ;;
      --to)   # --to rodd: a line FOR her, into her room, where her window's watcher wakes her
        case "${2:-}" in rodd|var|nanna) to=rodd ;; *) die "tell --to takes rodd, not '${2:-}'" ;; esac
        shift 2 ;;
      --proof)
        proof="${2:-}"; shift 2 ;;
      --class)
        case "${2:-}" in voice|ask|report) wclass="$2" ;; *) die "tell --class takes voice, ask or report, not '${2:-}'" ;; esac
        shift 2 ;;
      *) break ;;
    esac
  done
  case "$from" in *$'\e'*) die 'refusing a sender name carrying an escape sequence' ;; esac
  local text="$*"
  [ -n "${text//[[:space:]]/}" ] || die 'tell needs a message: rodd-arm.sh tell "the window is too wide"'
  case "$text" in *$'\e'*) die 'refusing a message carrying an escape sequence — one plain line only' ;; esac
  if [ -n "$proof" ] && python3 "$word" accept "$proof" "$(flatten "$text")" queue 2>/dev/null; then
    proven=1; from="Rödd (the voice)"; wclass=voice
  else
    [ -z "$proof" ] || printf 'rodd-arm: the proof did not verify — the line goes as an agent'"'"'s, not as Rödd'"'"'s\n' >&2
    if [ -z "$from" ]; then
      # shellcheck source=../agents/msg-origin.sh
      from="$(. "$ROOT/bin/agents/msg-origin.sh" 2>/dev/null && msg_origin 2>/dev/null)"
      [ -n "$from" ] || from="script unknown"
    fi
    if python3 "$word" claims "$from" 2>/dev/null; then
      from="agent unproven (claimed the voice, no proof)"
      [ "$wclass" != voice ] || wclass=""
    fi
  fi
  [ -n "$wclass" ] || wclass="$(tell_class "$from" "$text")"
  # THE ROAD BACK: a sender speaking from a pane carries it, so the holder's turn end can answer that pane
  # (bin/agents/reply.sh). Added after the class is read from the bare name. The operator's own voice, a
  # script and a full origin are left as they are.
  case "$from" in
    *" · "*|Rödd*|script*|"the Allfather"*|"reply door") ;;
    *)
      if [ -n "${HERDR_PANE_ID:-}" ] && . "$ROOT/bin/agents/msg-origin.sh" 2>/dev/null; then
        local pane; pane="$(_pane_of_self)"
        if [ -n "$pane" ]; then
          case "$from" in "agent "*) ;; *) from="agent $from" ;; esac
          from="$from · herdr pane $pane · $(hostname -s 2>/dev/null || uname -n)"
        fi
      fi ;;
  esac
  held_or_refuse
  if [ "$to" = rodd ]; then
    mkdir -p "$LIVESTATE/rodd" || die "cannot create the room's shelf $LIVESTATE/rodd"
    python3 - "$ROOM" "$from" "$(flatten "$text")" <<'PY' || die "the room write failed — nothing was handed over"
import json, sys, time
room, who, text = sys.argv[1:4]
with open(room, "a", encoding="utf-8") as fh:
    fh.write(json.dumps({"ts": int(time.time()), "from": who, "text": text}, ensure_ascii=False) + "\n")
PY
    printf 'rodd-arm-tell[1]{verb,delivered,to,room,chars}:\n  "tell","yes","rodd","%s","%s"\n' "$ROOM" "${#text}"
    return 0
  fi
  [ -x "$STATE_DOOR" ] || die "the queue door is missing ($STATE_DOOR) — the message was NOT handed over"

  # tabs and newlines are the queue's field separators: the door flattens them, so a
  # multi-line message arrives as ONE readable line rather than as a broken record.
  local epoch key payload
  epoch="$(now)"
  key="$(unique_key "$epoch")"
  payload="$(flatten "$from") to the arm holder: $(flatten "$text")"
  if [ "$proven" = 1 ]; then   # filed before the line is queued, so no drain can meet the line without it
    python3 "$word" keep "$LIVESTATE" "$(flatten "$text")" "$proof" \
      || die "the voice proof could not be filed under $LIVESTATE/rodd — nothing was handed over"
  fi
  "$STATE_DOOR" queue append signal "$key" "$payload" --queue "$QUEUE" --epoch "$epoch" --class "$wclass" >/dev/null 2>&1 \
    || die "the queue write to $QUEUE failed — nothing was handed over, and nothing claims it was"
  # The road to the holder's eyes (plan 369 item 1). `delivered` only means the line is in the queue;
  # `road` says how the holder's harness is woken to SEE it, and `shown` never claims more than is
  # known: `hook` = its own wake hook will raise it, `posted` = the gateway took it, `no` = no road.
  local road shown="no"
  case "${ROLE:-unknown}" in
    claude) road="claude Stop hook (asyncRewake) shows the wakes on the next turn boundary"; shown="hook" ;;
    pi|counsellor) road="pi watcher extension (gna-pi-watch) steers or follows up"; shown="hook" ;;
    hermes)
      local hw; hw="$(bash "$SCRIPT_DIR/hermes-arm-wake.sh" --state "$LIVESTATE" 2>&1 | awk 'NR==2' | cut -d'"' -f2)"
      case "$hw" in
        posted|none) road="hermes gateway post (hermes-arm-wake.sh): $hw"; shown="posted" ;;
        *) road="hermes gateway post failed — the line is queued, not seen"; shown="no" ;;
      esac ;;
    *) road="no wake road for harness '${ROLE:-unknown}' — queued, nobody was woken" ;;
  esac
  printf 'rodd-arm-tell[1]{verb,delivered,key,state_dir,queue,epoch,chars,class,shown,road}:\n'
  printf '  "tell","yes","%s","%s","%s","%s","%s","%s","%s","%s"\n' \
    "$key" "$LIVESTATE" "$QUEUE" "$epoch" "${#payload}" "$wclass" "$shown" "$road"
  return 0
}

# ── hear ───────────────────────────────────────────────────────────────────────
cmd_hear() {
  local want="${1:-$DEFAULT_SHOW}"
  case "$want" in
    ''|*[!0-9]*)
      case "$want" in all|ALL) want=all ;; *) die "hear takes a count or 'all', not '$want'" ;; esac ;;
  esac
  held_or_refuse
  local cursor="$LIVESTATE/rodd/.cursor"
  mkdir -p "$LIVESTATE/rodd" || die "cannot create the room's shelf $LIVESTATE/rodd"
  python3 - "$ROOM" "$cursor" "$want" <<'PY' || die "the room could not be read"
import json, os, sys, tempfile

room, cursor, want = sys.argv[1], sys.argv[2], sys.argv[3]
limit = None if want.isdigit() is False else int(want)

def q(value):
    return json.dumps(str(value), ensure_ascii=False)

raw = b""
try:
    with open(room, "rb") as fh:
        raw = fh.read()
except OSError:
    raw = b""

start = 0
try:
    start = int(open(cursor).read().strip() or 0)
except (OSError, ValueError):
    start = 0
if start < 0 or start > len(raw):
    start = 0

chunk = raw[start:]
# Only COMPLETE lines are consumed: a reply written mid-read is read whole on the next
# turn, never half-printed and never skipped.
cut = chunk.rfind(b"\n") + 1
consumed, tail = chunk[:cut], chunk[cut:]

def shown_at(value):
    """The room stores epoch seconds for parsing; whatever SHOWS the time renders it as Sol's line shape."""
    import time
    text = str(value)
    if text.isdigit():
        if os.environ.get("YMIR_TZ"):
            os.environ["TZ"] = os.environ["YMIR_TZ"]; time.tzset()
        return time.strftime("%Y-%m-%d %H:%M %Z", time.localtime(int(text)))
    return text

rows = []
for line in consumed.decode("utf-8", "replace").splitlines():
    line = line.strip()
    if not line:
        continue
    try:
        obj = json.loads(line)
    except ValueError:
        obj = {"text": line}
    if not isinstance(obj, dict):
        obj = {"text": str(obj)}
    rows.append((
        shown_at(obj.get("ts") or obj.get("at") or ""),
        str(obj.get("from") or obj.get("speaker") or "arm"),
        str(obj.get("text") or ""),
    ))

unread = len(rows)
shown = rows if limit is None else rows[:limit]
# A limited read stops at the first UNPRINTED reply: nothing is consumed unheard.
new_cursor = start + len(consumed)
if limit is not None and limit < unread:
    kept = consumed.split(b"\n")[:limit]
    new_cursor = start + sum(len(part) + 1 for part in kept)

print(f"rodd-arm-hear[1]{{verb,state_dir,room,unread,shown,cursor}}:")
print(f"  {q('hear')},{q(os.path.dirname(os.path.dirname(room)))},{q(room)},{q(unread)},{q(len(shown))},{q(new_cursor)}")
if shown:
    print("replies[%d]{at,from,text}:" % len(shown))
    for at, sender, text in shown:
        flat = " ".join(text.split())
        print(f"  {q(at)},{q(sender)},{q(flat)}")
else:
    print("replies[0]{at,from,text}:")

try:
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(cursor) or ".", prefix=".cursor-")
    with os.fdopen(fd, "w") as fh:
        fh.write(f"{new_cursor}\n")
    os.replace(tmp, cursor)
except OSError as exc:
    print(f"rodd-arm: the cursor could not be advanced ({exc}) — replies were shown, not consumed",
          file=sys.stderr)
    sys.exit(1)
if len(tail):
    print(f"rodd-arm: a reply is still being written ({len(tail)} bytes) — it will be read whole next time",
          file=sys.stderr)
PY
}

# ── room ───────────────────────────────────────────────────────────────────────
cmd_room() {
  held_or_refuse
  local lines=0
  [ -r "$ROOM" ] && lines="$(awk 'END{print NR}' "$ROOM")"
  printf 'rodd-arm-room[1]{verb,state_dir,room,lines,writer,reader}:\n'
  printf '  "room","%s","%s","%s","the arm holder","Rödd (a byte cursor, never a truncation)"\n' \
    "$LIVESTATE" "$ROOM" "$lines"
}

# ── check ──────────────────────────────────────────────────────────────────────
cmd_check() {
  if arm_probe; then
    printf 'rodd-arm[1]{verdict,holder_pid,role,state_dir,heartbeat_age_s}:\n  "held","%s","%s","%s","%s"\n' \
      "$PID" "${ROLE:-unknown}" "$LIVESTATE" "$AGE"
    return 0
  fi
  printf 'rodd-arm[1]{verdict,why}:\n  "no arm is held","%s"\n' "$ARM_WHY"
  return 3
}

# ── self-test ──────────────────────────────────────────────────────────────────
# A synthetic seat: a temp state dir, a live pid (this shell), and a lease that names it.
# Nothing touches the real arm: RODD_ARM_LEASE and YMIR_STATE_DIR point the door elsewhere.
self_test() {
  local rc pass=0 fail=0 out err
  T="$(mktemp -d)"   # global on purpose: the EXIT trap outlives this function
  trap 'rm -rf "$T"' EXIT
  export YMIR_STATE_DIR="$T/state"
  export RODD_ARM_LEASE="$T/state/.arm.lease"
  mkdir -p "$T/state"
  export RODD_ARM_SELF_TEST_PID=$$

  ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
  bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; printf '       %s\n' "${2:-}"; }
  run() { out="$("$0" "$@" 2>"$T/err")"; rc=$?; err="$(cat "$T/err")"; }
  want_rc() {  # <rc> <why>
    if [ "$rc" = "$1" ]; then ok "$2"; else bad "$2" "expected rc=$1 got rc=$rc · out=$(printf '%s' "$out" | head -2 | tr '\n' ' ') · err=$(printf '%s' "$err" | head -1)"; fi
  }
  has() {  # <needle> <why>
    case "$out" in *"$1"*) ok "$2" ;; *) bad "$2" "out=$(printf '%s' "$out" | head -3 | tr '\n' ' ')" ;; esac
  }
  # a TOON row's column, by position (the header names them; the row carries them)
  col() {  # <row-line> <column>
    printf '%s\n' "$out" | sed -n "${1}p" | sed 's/^  //' \
      | awk -F'","' -v c="$2" '{v=$c; gsub(/^"|"$/,"",v); print v}'
  }

  printf 'rodd-arm self-test\n'
  export YMIR_VOICE_KEY="$T/voice-key" YMIR_VOICE_SIGNERS="$T/voice-signers" XDG_STATE_HOME="$T/xdg"
  python3 "$(dirname "${BASH_SOURCE[0]}")/voice_word.py" enroll >/dev/null

  # 1 · no lease at all: nothing is held, and nothing is pretended
  run who
  want_rc 3 "who with no lease exits 3"
  has "no arm is held" "who with no lease says so"

  run tell "should not land"
  want_rc 3 "tell REFUSES with no lease"
  [ ! -s "$T/state/.wake-queue" ] && ok "tell with no lease wrote nothing" \
    || bad "tell with no lease wrote nothing" "the queue exists and is non-empty"

  # 2 · a lease naming a dead pid
  printf 'pid=999999 starttime=1 gen=4 mode=test session=none heartbeat=%s state=%s\n' \
    "$(now)" "$T/state" >"$RODD_ARM_LEASE"
  run who
  want_rc 3 "who with a dead pid exits 3"

  # 3 · a live lease, written exactly as the watcher writes it
  printf 'pid=%s starttime=%s gen=7 mode=self-test session=none heartbeat=%s state=%s\n' \
    "$$" "$(pid_starttime $$)" "$(now)" "$T/state" >"$RODD_ARM_LEASE"
  run who
  want_rc 0 "who with a live lease exits 0"
  has "\"$$\"" "who names the holder pid"
  has '"7"' "who names the generation"
  has "$T/state" "who names the lease's state dir, not a hardcoded one"
  case "$out" in *heartbeat_age_s*) ok "who reports the heartbeat's age" ;; *) bad "who reports the heartbeat's age" "$out" ;; esac

  run --check
  want_rc 0 "--check agrees the arm is held"

  # 4 · tell lands in the LEASE's queue, one line, tabs and newlines flattened
  run tell --proof "$(python3 "$(dirname "${BASH_SOURCE[0]}")/voice_word.py" sign "the Rödd window is too wide")" \
    "the Rödd window is too wide"
  want_rc 0 "tell with a held arm exits 0"
  [ "$(col 2 2)" = yes ] && ok "tell says delivered only because the door returned it" \
    || bad "tell says delivered only because the door returned it" "delivered=$(col 2 2)"
  [ -s "$T/state/.wake-queue" ] && ok "the wake landed in the lease's queue" \
    || bad "the wake landed in the lease's queue" "the queue is empty or absent"
  if [ -s "$T/state/.wake-queue" ]; then
    local qline; qline="$(cat "$T/state/.wake-queue")"
    [ "$(printf '%s\n' "$qline" | wc -l | tr -d ' ')" = 1 ] && ok "one wake is one line" || bad "one wake is one line" "$qline"
    case "$(printf '%s' "$qline" | cut -f3)" in signal) ok "the wake's kind is signal" ;; *) bad "the wake's kind is signal" "$qline" ;; esac
    case "$(printf '%s' "$qline" | cut -f4)" in rodd-*) ok "the wake's key is rodd-<epoch>" ;; *) bad "the wake's key is rodd-<epoch>" "$qline" ;; esac
    case "$(printf '%s' "$qline" | cut -f5)" in *"Rödd"*) ok "the wake names Rödd" ;; *) bad "the wake names Rödd" "$qline" ;; esac
    case "$(printf '%s' "$qline" | cut -f5)" in *"too wide"*) ok "the wake carries the text" ;; *) bad "the wake carries the text" "$qline" ;; esac
    [ "$(printf '%s' "$qline" | awk -F'\t' '{print NF}')" = 6 ] && ok "no field separator was smuggled in (five fields and the class)" \
      || bad "no field separator was smuggled in (five fields and the class)" "$(printf '%s' "$qline" | cat -A | head -1)"
    # plan 328: the voice's own line carries class=voice, so the drain presents it first
    [ "$(printf '%s' "$qline" | cut -f6)" = class=voice ] && ok "a tell from Rödd is class=voice" \
      || bad "a tell from Rödd is class=voice" "$qline"
  fi

  run tell "$(printf 'two\nlines\twith a tab')"
  want_rc 0 "a multi-line tell is accepted"
  [ "$(awk 'END{print NR}' "$T/state/.wake-queue")" = 2 ] && ok "a second tell does not overwrite the first" \
    || bad "a second tell does not overwrite the first" "$(cat "$T/state/.wake-queue")"
  [ "$(awk -F'\t' '{print $4}' "$T/state/.wake-queue" | sort -u | wc -l | tr -d ' ')" = 2 ] \
    && ok "the two wakes carry distinct keys" || bad "the two wakes carry distinct keys" "$(cat "$T/state/.wake-queue")"

  run tell "$(printf 'two\nlines')"
  [ "$(awk 'END{print NR}' "$T/state/.wake-queue")" = 3 ] && ok "a third tell inside the same second still lands" \
    || bad "a third tell inside the same second still lands" "$(cat "$T/state/.wake-queue")"

  # 4b · plan 328: an errand speaking through the arm is machinery, not a voice
  local q2="$T/state/.wake-queue"
  run tell --from "agent w9-errand" "w9-errand done: shipped"
  [ "$(tail -n1 "$q2" | cut -f6)" = class=report ] && ok "a tell from an agent is class=report" \
    || bad "a tell from an agent is class=report" "$(tail -n1 "$q2")"
  run tell --from "agent w9-errand" "w9-errand QUESTION: which road?"
  [ "$(tail -n1 "$q2" | cut -f6)" = class=ask ] && ok "an agent's question is class=ask" \
    || bad "an agent's question is class=ask" "$(tail -n1 "$q2")"
  run tell --class voice --from "agent w9-errand" "the operator said it through me"
  [ "$(tail -n1 "$q2" | cut -f6)" = class=voice ] && ok "--class names the class outright" \
    || bad "--class names the class outright" "$(tail -n1 "$q2")"
  run tell --class shout "x"
  want_rc 1 "an unknown --class is refused"
  head -n 3 "$q2" >"$q2.keep" && mv "$q2.keep" "$q2"

  # 5 · hear: nothing yet, then a reply the ARM wrote, then the cursor
  run hear
  want_rc 0 "hear with no room yet exits 0"
  [ "$(col 2 4)" = 0 ] && ok "hear with no room yet reports nothing unread" \
    || bad "hear with no room yet reports nothing unread" "unread=$(col 2 4)"

  mkdir -p "$T/state/rodd"
  printf '%s\n' '{"ts":"2026-11-08T21:10:00Z","from":"hoenir","text":"try the narrower window"}' \
    >"$T/state/rodd/room.jsonl"
  local before; before="$(cksum <"$T/state/rodd/room.jsonl")"
  run hear
  want_rc 0 "hear reads a reply the arm wrote"
  [ "$(col 2 4)" = 1 ] && ok "hear counts it unread" \
    || bad "hear counts it unread" "unread=$(col 2 4)"
  has "try the narrower window" "hear prints the reply's text"
  has "hoenir" "hear names who answered"
  [ "$(cksum <"$T/state/rodd/room.jsonl")" = "$before" ] && ok "reading did not touch the room" \
    || bad "reading did not touch the room" "the room changed while being read"

  run hear
  [ "$(col 2 4)" = 0 ] && ok "a second hear reports nothing new (the cursor advanced, and nothing was deleted)" \
    || bad "a second hear reports nothing new (the cursor advanced, and nothing was deleted)" "unread=$(col 2 4)"
  [ "$(wc -l <"$T/state/rodd/room.jsonl" | tr -d ' ')" = 1 ] && ok "the reply is still in the room after being read" \
    || bad "the reply is still in the room after being read" "the room lost its line"

  printf '%s\n' '{"ts":"2026-11-08T21:12:00Z","from":"hoenir","text":"and the second answer"}' >>"$T/state/rodd/room.jsonl"
  run hear
  has "and the second answer" "a new reply is read, and the old one is not repeated"

  # 6 · a stale heartbeat is not an arm
  printf 'pid=%s starttime=%s gen=7 mode=self-test session=none heartbeat=%s state=%s\n' \
    "$$" "$(pid_starttime $$)" "$(( $(now) - 3600 ))" "$T/state" >"$RODD_ARM_LEASE"
  run who
  want_rc 3 "a stale heartbeat means no arm is held"
  has "no arm is held" "a stale lease says so"

  # 7 · the lease names a state dir that does not exist: never invent one
  printf 'pid=%s starttime=%s gen=7 mode=self-test session=none heartbeat=%s state=%s\n' \
    "$$" "$(pid_starttime $$)" "$(now)" "$T/no-such-state" >"$RODD_ARM_LEASE"
  run tell "nowhere"
  want_rc 3 "an absent state dir is refused, never invented"
  [ ! -d "$T/no-such-state" ] && ok "the door did not create the dir it was not given" \
    || bad "the door did not create the dir it was not given" "$T/no-such-state exists"

  printf 'rodd-arm self-test: %s passed, %s failed\n' "$pass" "$fail"
  [ "$fail" = 0 ]
}

# ── hold / release ────────────────────────────────────────────────────────────
# Rödd may HOLD the helm (plan 254): take a vacant lock, write her role into the
# sidecar the arm daemon reads, and announce the handover in the room. A release
# gives it back and clears the sidecar. Never a forced steal — the lock refuses a
# live holder, and so does this door, with the holder's pid named.
require_lock_lib() {
  local gl="$ROOT/bin/vault/gleipnir-lock-lib.sh"
  [ -r "$gl" ] || die "the lock library is missing ($gl) — hold/release cannot run"
  # shellcheck source=../vault/gleipnir-lock-lib.sh
  . "$gl"
}

room_append() {  # <state-dir> <from> <text> — one append-only line, never a truncation
  local st="$1" from="$2" text="$3"
  mkdir -p "$st/rodd" 2>/dev/null || return 1
  python3 - "$st/rodd/room.jsonl" "$from" "$text" <<'PY' || return 1
import json, sys, time
room, who, text = sys.argv[1:4]
line = {"ts": int(time.time()), "from": who, "text": " ".join(text.split())}
with open(room, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(line, ensure_ascii=False) + "\n")
PY
}

# ── the holder's own role (2026-11-19) ──────────────────────────────────────
# A hold declares the CALLER's role, never Rödd's. Measured: a hold from a pi seat wrote
# `role=rodd`, so the sidecar said Rödd held a helm a counsellor was working, and the role
# had to be corrected by hand. The role is the session's harness, read the way the arm
# client reads it (pi → counsellor, the rest keep their name); a session whose harness is
# not one we know is the counsellor. `--role rodd` (or BROKK_ARM_ROLE=rodd) is Rödd's own hold.
hold_role_known() {
  case "$1" in rodd|counsellor|pi|opencode|claude|cursor|codex|grok|kimi|muse|hermes) return 0 ;; *) return 1 ;; esac
}
hold_role_of() {  # <pid> -> the role its harness works
  local c=""
  c="$(tr -d '\n' <"/proc/$1/comm" 2>/dev/null || true)"
  [ -n "$c" ] || c="$(ps -o comm= -p "$1" 2>/dev/null | sed 's#.*/##' | tr -d '[:space:]' || true)"
  case "$c" in
    pi) printf 'counsellor' ;;
    opencode|claude|cursor|codex|grok|kimi|muse|hermes) printf '%s' "$c" ;;
    *) printf 'counsellor' ;;
  esac
}

# The machine's Telegram bot is read by the arm holder's harness and nobody else. A fault here is
# said, never fatal: the helm has already moved.
telegram_follows_arm() {  # [--released]
  local door="$ROOT/bin/notify/telegram-reader.sh" out
  [ -x "$door" ] || return 0
  # stderr, so the verb's own row stays the only thing on stdout; a machine that has not opted in is silent
  if out="$(bash "$door" sync "$@" 2>&1)"; then
    case "$out" in *'"off"'*|*'"private-seat"'*) ;; *) printf '%s\n' "$out" >&2 ;; esac
  else
    printf '%s\nrodd-arm: the Telegram reader did not move — bin/notify/telegram-reader.sh status\n' "$out" >&2
  fi
}

cmd_hold() {
  local want_role="${BROKK_ARM_ROLE:-}"
  while [ $# -gt 0 ]; do
    case "$1" in
      --role) want_role="${2-}"; shift 2 ;;
      --role=*) want_role="${1#--role=}"; shift ;;
      *) die "unknown hold argument: $1 (hold [--role <role>])" ;;
    esac
  done
  if [ -n "$want_role" ] && ! hold_role_known "$want_role"; then
    die "unknown role '$want_role' — a hold names rodd, counsellor, or a harness name"
  fi
  resolve_roots
  require_lock_lib
  # ── THE SPEECH GATE (plan 001 §4 F3) ────────────────────────────────────────
  # THE ARM MAY NOT BE HELD BY A HAND THAT CANNOT SPEAK. Measured 2026-11-17 on the heart:
  # the arm read `held`, heartbeat 3 s, and its holder was `python3 -m ymir_runtime watch run`
  # (lease role=unknown) — a supervisor with no mind. A tell was handed to it and nothing
  # answered, because the thing holding the arm has no model heartbeat to answer WITH.
  #
  # The verdict is the lock module's own: `session-pid` walks the process ancestry and returns
  # the live HARNESS when one stands there, and the calling shell when none does. So a caller
  # whose resolved session IS its own shell has no agent in its tree — a watcher, a cron, a
  # `sleep` — and it is refused with that fact named. One implementation answers `who can
  # speak` (src/ymir_runtime/state/lock.py); this gate only asks it.
  local _sp_sess _sp_parent
  _sp_sess="$(bash "$STATE_DOOR" lock session-pid --shell-pid $$ 2>/dev/null | head -1)"
  if [ -z "$_sp_sess" ] || [ "$_sp_sess" = "$$" ] || [ "$_sp_sess" = "$PPID" ]; then
    _sp_parent="$(tr -d '\n' <"/proc/${PPID}/comm" 2>/dev/null)"
    refuse "the helm is NOT taken: this session cannot speak — no agent harness stands in its process tree (the lock resolves it to pid ${_sp_sess:-$$}, a shell${_sp_parent:+ whose parent is ${_sp_parent}}), and a watcher has no model heartbeat to answer a tell with"
  fi
  kill -0 "$_sp_sess" 2>/dev/null \
    || refuse "the helm is NOT taken: the session the lock resolves (pid $_sp_sess) is not alive — a dead hand cannot speak"
  # THE HOLDER GATE (plans 254 B1c · 257 H7): a session that cannot resolve its own
  # host or its fleet role may NOT take the helm — it stands read-only and names the
  # field. A supervisor that does not know which machine it stands on cannot tell its
  # own wakes from a peer's.
  if [ -x "$ROOT/bin/seat/helm-identity.sh" ]; then
    bash "$ROOT/bin/seat/helm-identity.sh" --check >/dev/null 2>&1 \
      || refuse "the helm is NOT taken: $(bash "$ROOT/bin/seat/helm-identity.sh" --check 2>&1 | head -1)"
  fi
  # The seat and the charter come from the roster (the same row the gate just read), so the
  # sidecar the arm reads names WHO holds the helm, never only `rodd`.
  local ident="" seat="" charter=""
  if [ -x "$ROOT/bin/seat/helm-identity.sh" ]; then
    ident="$(bash "$ROOT/bin/seat/helm-identity.sh" --check 2>/dev/null | sed -n '2p')"
    seat="$(printf '%s' "$ident" | awk -F'","' '{gsub(/^ *"/,"",$1); print $1}')"
    charter="$(printf '%s' "$ident" | awk -F'","' '{print $2}' | sed 's/ · /,/g; s/ /-/g')"
  fi
  [ -n "$seat" ] || seat=unnamed
  [ -n "$charter" ] || charter=none
  gleipnir_session_pid _sess; local sess="${_sess:-$$}"
  gleipnir_lock_owner _owner
  if [ -n "$_owner" ] && gleipnir_pid_alive "$_owner" \
     && ! bash "$ROOT/bin/records/ymir-state.sh" lock standin "$_owner" >/dev/null 2>&1; then
    refuse "the helm is held by another live session (pid $_owner) — a hold never steals; release it first"
  fi
  gleipnir_lock_acquire || refuse "the helm could not be taken — another live session holds it (a hold never steals)"
  # The arm reads this sidecar from the state dir ITS lease names; the home's state dir is
  # only the answer when no lease exists yet (a hold that wrote elsewhere left the lease
  # at role=unknown and Eir's roddhelm red).
  local side="$STATE_ROOT" lst=""
  [ -r "$LEASE" ] && lst="$(lease_field "$LEASE" state)"
  [ -n "$lst" ] && [ -d "$lst" ] && side="$lst"
  local role="${want_role:-$(hold_role_of "$sess")}"
  printf 'role=%s session=%s seat=%s charter=%s\n' "$role" "$sess" "$seat" "$charter" > "$side/.arm.role" 2>/dev/null || true
  if [ "$role" = rodd ]; then
    room_append "$STATE_ROOT" "Nanna" "hold: Rödd takes the helm (session $sess)" || true
  else
    room_append "$STATE_ROOT" "Nanna" "hold: the $role ($seat) takes the helm (session $sess)" || true
  fi
  printf 'rodd-arm-hold[1]{verb,holder_pid,role,state_dir,speaks}:\n  "hold","%s","%s","%s","yes (session pid %s stands in the process tree)"\n' \
    "$sess" "$role" "$STATE_ROOT" "$_sp_sess"
  telegram_follows_arm
  return 0
}

cmd_release() {
  resolve_roots
  require_lock_lib
  gleipnir_session_pid _sess; local sess="${_sess:-$$}"
  gleipnir_lock_owner _owner
  if [ -n "$_owner" ] && [ "$_owner" != "$sess" ]; then
    refuse "this session (pid $sess) does not hold the helm — the holder is pid $_owner; a release never steals"
  fi
  # The sidecar is read where the hold WROTE it (the lease's state dir when one exists), and a
  # release with no sidecar names the releasing session's own role — never Rödd by default
  # (2026-11-19: the release line said "Rödd gives the helm back" for a counsellor's helm).
  local role="" side="$STATE_ROOT" lst=""
  [ -r "$LEASE" ] && lst="$(lease_field "$LEASE" state)"
  [ -n "$lst" ] && [ -d "$lst" ] && side="$lst"
  role="$(sed -n 's/^role=\([^ ]*\).*/\1/p' "$side/.arm.role" 2>/dev/null | head -1)"
  [ -n "$role" ] || role="$(hold_role_of "$sess")"
  gleipnir_lock_release
  rm -f "$side/.arm.role" "$STATE_ROOT/.arm.role" 2>/dev/null || true
  if [ "$role" = rodd ]; then
    room_append "$STATE_ROOT" "Nanna" "release: Rödd gives the helm back (session $sess)" || true
  else
    room_append "$STATE_ROOT" "Nanna" "release: the $role gives the helm back (session $sess)" || true
  fi
  printf 'rodd-arm-release[1]{verb,released,state_dir}:\n  "release","yes","%s"\n' "$STATE_ROOT"
  telegram_follows_arm --released
  return 0
}

# ── main ───────────────────────────────────────────────────────────────────────
case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") usage 0 ;;
  who) shift; cmd_who ;;
  tell) shift; cmd_tell "$@" ;;
  hear) shift; cmd_hear "${1:-$DEFAULT_SHOW}" ;;
  room) shift; cmd_room ;;
  hold) shift; cmd_hold "$@" ;;
  release) shift; cmd_release ;;
  --check|check) shift; cmd_check ;;
  --self-test|self-test) shift; self_test ;;
  *) printf 'error: unknown verb %s\nhelp: rodd-arm.sh [who|tell <text>|hear [n]|room|hold|release|--check|--self-test]\n' "$1" >&2; exit 2 ;;
esac
