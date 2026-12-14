#!/usr/bin/env bash
# saga-wake-drain.sh - present durable Brokk wakes, or acknowledge them.
#
# Sága sees the queue. `drain` (default) prints each durable wake; `ack` drops
# the queues once the wakes have been handled. Ported/trimmed from the upstream
# wake-drain contract for plan 29.
#
# Usage: saga-wake-drain.sh [drain [--full]|drain --id <id>|ack [<id>…|--all-read] [--force]|start|classes]
#   drain           present every wake WHOLE, or as `<first part>… [+n chars · whole: … drain --id <id>]`
#   drain --id <id> print one wake whole, from the queue or (once acked) from the ledger
#   ack <id> …      drop only ids printed whole by the last drain (or a drain --id); an unknown id is refused
#   ack --all-read  drop every wake printed whole by the last drain (bare `ack` is the same)
#   ack <id> --force  drop an id never printed whole; writes one runes line naming the caller
#   start    the session start's drain: present, write the ledger, ack what it SHOWED, report what was owed
#   --full   every line, uncollapsed (still in class order) — how a collapsed report is opened
#   classes  one machine row, `voice=N ask=N report=N`, plus ` critical=N` when a CRITICAL notice waits
#            (plan 344), read-only (the arm extension asks it)
#
# PRESENTED IS NOT READ (plan 425). An ack consumes only what was printed WHOLE: a wake longer than
# SAGA_DRAIN_WHOLE_MAX (400) characters is printed as its first part with its id and is NOT marked; a
# collapsed report row is NOT marked; a wake past SAGA_DRAIN_LIMIT is not printed and NOT marked. Every
# acked wake is written whole to <state>/wake-ledger.log (`ACKED <utc>\t<id>\t<line>`), so `drain --id`
# recovers it. A missing queue file is REPORTED (`wake queue: MISSING`), never read as 0 pending.
#
# PEOPLE FIRST (plan 328). The queue is presented by CLASS, not by arrival: `voice` (Rödd,
# the mail desk, Telegram, the operator), then `ask` (an errand's question), then `report`
# (done / report filed / progress) — FIFO inside a class. The first line names the shape,
# `voice n · ask n · report n`, and routine errand reports collapse to one counted line with
# their ids. Collapsing is presentation only: the ack still consumes exactly the presented
# lines that were printed WHOLE (a multiset diff); a collapsed report is opened with `drain --full`
# or `drain --id <id>` before it can be acked (plan 425).
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
BROKK_HOME="${BROKK_HOME:-$ROOT}"
# The queue lives in the OPERATOR's state, never the code tree (Rule 04). Resolve
# it exactly as every shell tool does, so a standalone drain sees the same queue
# the watcher fills. It once defaulted to $BROKK_HOME/state (the TREE) and
# reported "0 pending" while the hoard queue held unhandled wakes (2026-09-23).
if [ -z "${BROKK_STATE_OVERRIDE:-}" ]; then
  if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
    for _c in "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../vault/hoard-lib.sh" "$SCRIPT_DIR/../../vault/hoard-lib.sh"; do
      [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
    done
    unset _c
  fi
  hoard_state_dir _HS 2>/dev/null && BROKK_STATE_OVERRIDE="$_HS"
  unset _HS
fi
STATE="${BROKK_STATE_OVERRIDE:-$BROKK_HOME/state}"

mkdir -p "$STATE"
QUEUE="$STATE/.wake-queue"
# The FM runner's own durable queue (its published check-wakes) lives under the
# .agents home, not the main state. The watcher hollers on BOTH doors; a drain
# that reads only one lets strikes hide in the other. Combine them here.
. "$SCRIPT_DIR/sol-lib.sh"
FMQ="$SCRIPT_DIR/../../state/procevent/.wake-queue"
# where the classifier finds the voice proof: the reader of bin/voice/voice_word.py and the state it was filed in
export WAKE_STATE="$STATE" WAKE_VOICE_DIR="$SCRIPT_DIR/../voice"

# ── the classes (plan 328) ───────────────────────────────────────────────────────
# One reader for every line shape the queue holds: a trailing `class=<c>` field written by
# the door that knows its source wins; an older, unmarked line is classed by its source —
# the mail desk, a tell from a person, the operator's own word are voice; a QUESTION or a
# needs-decision is ask; everything else is machinery, a report.
# Input: queue lines on stdin. WAKE_ORDER_MODE=present prints records `<tag>\t<text>`:
#   S  the summary   ·  W  one line to present (class tail stripped)   ·  R  the collapsed reports
# WAKE_ORDER_MODE=classes prints `voice=N ask=N report=N`. WAKE_ORDER_FULL=1 collapses nothing.
WAKE_ORDER_PY='
import os, re, sys
CLASS_TAIL = re.compile(r"\tclass=(voice|ask|report)\s*$")
STAMP = re.compile(r"^\d{4}-\d\d-\d\d \d\d:\d\d[^—]*—\s*")
AGENT = re.compile(r"^(agent|eindri|Eindri|seat|script)\s|^w[A-Za-z0-9]*[-:]p\d")
sys.path.insert(0, os.environ.get("WAKE_VOICE_DIR", ""))
try:
    import voice_word
except ImportError:
    voice_word = None
SENDER = "Rödd (the voice) to the arm holder: "
def voice(line):
    # Rödd is his voice only with her seat s proof on file; the line s own words prove nothing
    if voice_word is None:
        return None, line.replace("[from the Allfather, by voice", "[claimed: the Allfather, by voice")
    body = body_of(CLASS_TAIL.sub("", line))
    if body.startswith(SENDER) and voice_word.proven(os.environ.get("WAKE_STATE", ""), body[len(SENDER):]):
        return True, CLASS_TAIL.sub("", line).replace(SENDER, voice_word.MARK + " " + SENDER, 1)
    line = line.replace("[from the Allfather, by voice", "[claimed: the Allfather, by voice")
    if body.startswith(SENDER):
        return False, line.replace(SENDER, "unproven claim of the voice (not his word) to the arm holder: ", 1)
    return None, line
ASK = re.compile(r"\bQUESTION\b|needs-decision|\bblocked:")
def body_of(line):
    f = line.split("\t")
    if len(f) >= 5 and f[0].isdigit() and f[1].isdigit():
        line = "\t".join(f[4:])
    return STAMP.sub("", line)
def classify(line):
    his, line = voice(line)
    if his:
        return "voice", line
    if his is False:
        m = CLASS_TAIL.search(line)
        return "report", line[:m.start()] if m else line
    m = CLASS_TAIL.search(line)
    if m:
        return m.group(1), line[:m.start()]
    text = body_of(line)
    if re.search(r"(^|— )mail: \d+ new", text) or text.startswith("mail:"):
        return "voice", line
    t = re.match(r"(.+?) to the arm holder: ", text)
    if t and not AGENT.search(t.group(1)):
        return "voice", line
    if (not t and "[from the Allfather" in text) or re.match(r"(?i)telegram\b", text):
        return "voice", line
    if ASK.search(text):
        return "ask", line
    return "report", line
ID = [re.compile(r"^(?:eindri|seat) (\S+?):? "), re.compile(r"^agent (\S+?)(?: · .*?)? to the arm holder: ")]
def report_id(line):
    text = body_of(line)
    for rx in ID:
        m = rx.search(text)
        if m:
            return m.group(1)
    return ""
import hashlib
def wake_id(raw):
    return "w" + hashlib.sha1(raw.encode("utf-8", "replace")).hexdigest()[:10]
lines = [l.rstrip("\n") for l in sys.stdin if l.strip()]
groups = {"voice": [], "ask": [], "report": []}
RAW = {}
for l in lines:
    c, shown = classify(l)
    groups[c].append(shown)
    RAW.setdefault(shown, []).append(l)
def env_int(name, dflt):
    try:
        return int(os.environ.get(name, str(dflt)))
    except ValueError:
        return dflt
WHOLE_MAX = env_int("SAGA_DRAIN_WHOLE_MAX", 400)
PART = env_int("SAGA_DRAIN_PART", 200)
LIMIT = env_int("SAGA_DRAIN_LIMIT", 0)
record_path = os.environ.get("WAKE_RECORD_OUT", "")
record = []
shown_n = [0]
held = [0]
def present(shown):
    raw = RAW[shown].pop(0) if RAW.get(shown) else shown
    wid = wake_id(raw)
    if LIMIT and shown_n[0] >= LIMIT:
        held[0] += 1
        return
    shown_n[0] += 1
    if len(shown) <= WHOLE_MAX:
        record.append(raw)
        print("W\t" + shown + " [id " + wid + "]")
    else:
        print("W\t" + shown[:PART] + "… [+%d chars, not marked read · whole: saga-wake-drain.sh drain --id %s]" % (len(shown) - PART, wid))
mode = os.environ.get("WAKE_ORDER_MODE", "present")
n = {c: len(v) for c, v in groups.items()}
# PLAN 344: severity is not a class. A CRITICAL notice stays a report, but the watcher must not let it
# wait for the turn boundary, so it is counted beside the classes (only when there is one).
CRITICAL = re.compile(r"(?:^|\s)notify \S+ CRITICAL ")
if mode == "classes":
    critical = sum(1 for l in lines if CRITICAL.search(l))
    print("voice=%d ask=%d report=%d" % (n["voice"], n["ask"], n["report"]) + (" critical=%d" % critical if critical else ""))
    raise SystemExit(0)
print("S\tvoice %d · ask %d · report %d" % (n["voice"], n["ask"], n["report"]))
for l in groups["voice"] + groups["ask"]:
    present(l)
full = os.environ.get("WAKE_ORDER_FULL") == "1"
try:
    at = int(os.environ.get("SAGA_DRAIN_COLLAPSE_AT", "2"))
except ValueError:
    at = 2
# a lone report is shown whole: a collapsed row of one hides more than it saves
if sum(1 for l in groups["report"] if report_id(l)) < at:
    full = True
ids, loose, veils, wids = [], [], [], []
VEIL = re.compile(r"\[veil (veil-\d+-[0-9a-f]+)")
for l in groups["report"]:
    rid = "" if full else report_id(l)
    if rid:
        if re.search(r"FAILED|\bfailed\b|DEAD", body_of(l)):
            rid += "(failed)"
        ids.append(rid)
        wids.append(wake_id(RAW[l][0] if RAW.get(l) else l))
        # a collapsed line still owes its Veil receipt: the id the holder answers rides the row, or it is never seen
        veils.extend(v for v in VEIL.findall(l) if v not in veils)
    else:
        loose.append(l)
if ids:
    seen = {}
    for i in ids:
        seen[i] = seen.get(i, 0) + 1
    names = ", ".join(k if v == 1 else "%s×%d" % (k, v) for k, v in seen.items())
    owed = (" · the ack records RECEIVED for %d veil id(s) (by hand: bin/agents/veil.sh received <id>; accepted or rework is still yours): %s" % (len(veils), ", ".join(veils))) if veils else ""
    print("R\t%d errand report line(s), collapsed and NOT marked read — %s%s · wake ids %s · each stays queued until it is printed whole: saga-wake-drain.sh drain --full (or drain --id <id>) · the report: state/eindri-reports/<id>.md" % (len(ids), names, owed, " ".join(wids)))
for l in loose:
    present(l)
if held[0]:
    print("N\t%d more wake(s) past the limit of %d — not printed, not marked read; drain again" % (held[0], LIMIT))
if record_path:
    with open(record_path, "w") as f:
        f.write("".join(r + "\n" for r in record))
'

# THE HELM OWNS THE ACK (2026-11-11). The home's queue is drained by the session that holds the lock; a
# second session that acks it eats the helm's wakes. True (and prints the owner) when the lease names THIS
# state dir and a live session that is not the caller holds the lock. YMIR_ACK_ANY=1 is the loud override.
# THE HOLDER MAY ACKNOWLEDGE FROM ANY SHELL IT OWNS (2026-11-19): the session is the owner, whichever of
# its children asks.
arm_is_anothers() {
  local lease="$STATE/.arm.lease" owner sess
  [ -z "${YMIR_ACK_ANY:-}" ] && [ -r "$lease" ] && grep -qE "(^| )state=$STATE( |$)" "$lease" 2>/dev/null || return 1
  owner="$(bash "$SCRIPT_DIR/../records/ymir-state.sh" lock owner 2>/dev/null | tr -d '[:space:]')"
  sess="$(bash "$SCRIPT_DIR/../records/ymir-state.sh" lock session-pid 2>/dev/null | tr -d '[:space:]')"
  [ -n "$owner" ] && [ -d "/proc/$owner" ] && [ "${sess:-}" != "$owner" ] \
    && ! bash "$SCRIPT_DIR/../records/ymir-state.sh" lock owned --shell-pid "$$" >/dev/null 2>&1 \
    && ! bash "$SCRIPT_DIR/../records/ymir-state.sh" lock standin "$owner" >/dev/null 2>&1 || return 1
  printf '%s' "$owner"
}

# Remove exactly the lines of <list> from <queue> (a multiset diff), without losing a wake that arrives
# meanwhile (plan 369 item 16). The queue is moved aside first and what stays is APPENDED back, so a writer
# never meets a rewrite of the file it appends to. A move left over from a killed run is returned first.
# Every line it removes is first written WHOLE to <ledger> (`<tag> <utc>\t<id>\t<line>`), before the moved queue is
# unlinked, so an acked wake is always recoverable with `drain --id` (plan 425). The queue file is left in place, empty
# when nothing remains: an absent queue is a fault the drain reports, so the ack must never be what removes it.
consume_lines() { # <queue> <list> [<ledger> [<tag>]]
  [ -f "$2" ] || return 0
  python3 - "$1" "$2" "${3:-}" "${4:-ACKED}" <<'PY' 2>/dev/null || true
import collections, datetime, hashlib, os, sys
queue, listed, ledger, tag = sys.argv[1:5]
removed = []
def to_ledger():
    if not ledger or not removed:
        return
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    with open(ledger, "a") as out:
        for l in removed:
            wid = "w" + hashlib.sha1(l.encode("utf-8", "replace")).hexdigest()[:10]
            out.write("%s %s\t%s\t%s\n" % (tag, now, wid, l))
aside = queue + ".consuming"
def give_back(lines):
    if lines:
        with open(queue, "a") as out:
            out.write("".join(l + "\n" for l in lines))
if os.path.exists(aside):
    give_back(open(aside).read().splitlines()); os.remove(aside)
want = collections.Counter(open(listed).read().splitlines())
if not want or not os.path.exists(queue):
    raise SystemExit(0)
os.rename(queue, aside)
# A writer that opened the queue just before the move still writes into the moved file (`>>` opens,
# writes, closes). Measured on the heart under load (2026-12-12): 1 of 600 wakes was written there
# after it was read and before it was removed, and the ack lost it. So the move settles before the
# read, and whatever the moved file grew by after the read is given back too, never unlinked unread.
import time
time.sleep(0.05)
with open(aside, "rb") as f:
    raw = f.read()
keep = []
for l in raw.decode("utf-8", "replace").splitlines():
    if want.get(l, 0) > 0:
        want[l] -= 1
        removed.append(l)
    else:
        keep.append(l)
give_back(keep)
while True:
    with open(aside, "rb") as f:
        f.seek(len(raw))
        late = f.read()
    if not late:
        break
    raw += late
    give_back(late.decode("utf-8", "replace").splitlines())
    time.sleep(0.05)
to_ledger()
if not os.path.exists(queue):
    open(queue, "a").close()
os.remove(aside)
PY
}

# THE DRAIN IS THE RECEIPT (plan 410). A wake the arm holder acknowledges reached the helm's turn, so every
# `[veil <id>]` in it is RECEIVED (never ACCEPTED; owed work stays owed). Only the ledger beside this queue is
# written, so a worker seat draining its own queue receipts nothing, and neither does the YMIR_ACK_ANY override
# from a session that is not the holder. It runs detached: the duty reading may ask GitHub, and the ack must not
# wait. VEIL_DRAIN_SYNC=1 runs it in line (tests).
drain_receipt() {  # [file…] the lines acknowledged (default: everything the last drain printed)
  local door="$SCRIPT_DIR/../agents/veil.sh" ledger="${VEIL_STATE:-$STATE/veil}" ids
  [ -r "$door" ] && [ -s "$ledger/ledger.jsonl" ] || return 0
  ( YMIR_ACK_ANY=''; arm_is_anothers >/dev/null ) && return 0
  [ "$#" -gt 0 ] || set -- "$STATE/.wake-drained" "$STATE/.wake-fmq-drained"
  ids="$(cat "$@" 2>/dev/null \
        | grep -oE '\[veil veil-[0-9]+-[0-9a-f]+' | awk '{print $2}' | sort -u)"
  [ -n "$ids" ] || return 0
  if [ "${VEIL_DRAIN_SYNC:-0}" = 1 ]; then
    # shellcheck disable=SC2086
    VEIL_STATE="$ledger" bash "$door" drained $ids >/dev/null 2>&1 || return 0
  else
    # shellcheck disable=SC2086
    VEIL_STATE="$ledger" nohup bash "$door" drained $ids </dev/null >/dev/null 2>&1 &
  fi
}

# The wake id: `w` + the first 10 hex of sha1(the raw queue line). The same in the presenter and here.
# stdin: lines · stdout: `<id>\t<line>`
wake_ids() {
  python3 -c 'import hashlib,sys
for l in sys.stdin:
    l = l.rstrip("\n")
    if l: print("w" + hashlib.sha1(l.encode("utf-8", "replace")).hexdigest()[:10] + "\t" + l)'
}

case "${1:-drain}" in
  -h|--help) sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  ack|--ack)
    if ! _owner="$(arm_is_anothers)"; then :; else
      printf 'error: the arm is held by session %s; this queue is its to acknowledge, not yours\nhelp: tell the arm holder over the arm (bin/voice/rodd-arm.sh tell --from <you> "...") — YMIR_ACK_ANY=1 overrides\n' "$_owner" >&2
      exit 3
    fi
    shift
    _force=0; _all=0; _ids=()
    for _a in "$@"; do
      case "$_a" in
        --force) _force=1 ;;
        --all-read) _all=1 ;;
        w[0-9a-f]*) _ids+=("$_a") ;;
        *) printf 'error: ack takes wake ids (w + 10 hex), --all-read or --force, not %s\n' "$_a" >&2; exit 2 ;;
      esac
    done
    if [ "${#_ids[@]}" -gt 0 ] && [ "$_all" = 1 ]; then
      printf 'error: ack takes ids OR --all-read, not both\n' >&2; exit 2
    fi
    if [ "$_force" = 1 ] && [ "${#_ids[@]}" = 0 ]; then
      printf 'error: --force names the ids it drops (ack <id> … --force); it never drops a batch\n' >&2; exit 2
    fi
    _ledger="$STATE/wake-ledger.log"
    if [ "${#_ids[@]}" -gt 0 ]; then
      # ACK BY ID (plan 425): an id is dropped only when the last drain printed it WHOLE. One unknown id refuses
      # the whole call, so a typo never half-acks. --force takes an id from the queue itself, and says so in Runes.
      _list="$(mktemp "$STATE/.wake-ack.XXXXXX")"; _rec_list="$(mktemp "$STATE/.wake-receipt.XXXXXX")"; _forced=""; _bad=""
      _rec_ids="$( [ -s "$STATE/.wake-drained" ] && wake_ids <"$STATE/.wake-drained")"
      _q_ids="$( [ -s "$QUEUE" ] && wake_ids <"$QUEUE")"
      for _i in "${_ids[@]}"; do
        _hit="$(printf '%s\n' "$_rec_ids" | awk -F'\t' -v i="$_i" '$1==i' | cut -f2-)"
        if [ -n "$_hit" ]; then
          printf '%s\n' "$_hit" >>"$_list"
          # only a wake printed whole is receipted; a forced line never reached the helm's turn
          printf '%s\n' "$_hit" >>"$_rec_list"
          continue
        fi
        _qhit="$(printf '%s\n' "$_q_ids" | awk -F'\t' -v i="$_i" '$1==i' | cut -f2-)"
        if [ "$_force" = 1 ] && [ -n "$_qhit" ]; then printf '%s\n' "$_qhit" >>"$_list"; _forced="$_forced $_i"; continue; fi
        if [ -n "$_qhit" ]; then _bad="$_bad $_i(queued, never printed whole — read it: saga-wake-drain.sh drain --id $_i)"
        else _bad="$_bad $_i(not in the queue)"; fi
      done
      if [ -n "$_bad" ]; then
        rm -f "$_list" "$_rec_list"
        printf 'error: nothing acknowledged — refused:%s\nhelp: an ack drops only a wake printed whole; --force overrides and is written to Runes\n' "$_bad" >&2
        exit 4
      fi
      consume_lines "$QUEUE" "$_list" "$_ledger" ACKED
      drain_receipt "$_rec_list"
      # the acked lines leave the record too, so a second ack of the same id is refused
      if [ -s "$STATE/.wake-drained" ]; then
        python3 - "$STATE/.wake-drained" "$_list" <<'PY' 2>/dev/null || true
import collections, sys
rec, lst = sys.argv[1:3]
want = collections.Counter(open(lst).read().splitlines())
keep = []
for l in open(rec).read().splitlines():
    if want.get(l, 0) > 0: want[l] -= 1
    else: keep.append(l)
open(rec, "w").write("".join(k + "\n" for k in keep))
PY
      fi
      rm -f "$_list" "$_rec_list"
      if [ -n "$_forced" ]; then
        _who="${YMIR_SEAT:-${USER:-unknown}} (pid $PPID, ${BROKK_SESSION_PID:+session $BROKK_SESSION_PID, }tty $(tty 2>/dev/null || echo none))"
        if [ -r "$SCRIPT_DIR/../records/runes-append.sh" ]; then
          # shellcheck source=bin/records/runes-append.sh
          . "$SCRIPT_DIR/../records/runes-append.sh"
          runes_append "wake-drain" "wake.ack.force" --message "forced ack of wake(s) never printed whole:$_forced — by $_who; each is in the wake ledger" >/dev/null \
            || printf 'warning: the forced ack was done but its runes line could not be written\n' >&2
        fi
        printf 'wake queue: FORCED ack of%s (never printed whole) — written to Runes and the ledger\n' "$_forced"
      fi
      printf 'wake queue: acknowledged %s wake(s) by id; each is kept whole in the ledger (drain --id <id>)\n' "${#_ids[@]}"
      exit 0
    fi
    # --all-read (and a bare ack): consume EXACTLY what the last drain printed WHOLE — never a wake that arrived
    # after it, was truncated to its first part, collapsed into a report row or held past the limit (plan 425).
    # The old full-truncate ate undrained wakes (the ack race); then an ack ate what was only PRESENTED.
    # A multiset diff: handled lines leave, newer lines stay. Each one leaves a whole copy in the ledger.
    consume_lines "$QUEUE" "$STATE/.wake-drained" "$_ledger" ACKED
    consume_lines "$FMQ" "$STATE/.wake-fmq-drained" "$_ledger" ACKED
    drain_receipt
    rm -f "$STATE/.wake-drained" "$STATE/.wake-fmq-drained"
    # The flood-brake hash clears only when both doors are truly empty, so a
    # later terminal wake signals cleanly; preserved newer wakes keep it set.
    if [ ! -s "$QUEUE" ] && { [ ! -f "$FMQ" ] || [ ! -s "$FMQ" ]; }; then
      rm -f "$STATE/.wake-last-hash" 2>/dev/null || true
      printf 'wake queue: acknowledged (0 pending)\n'
    else
      printf 'wake queue: acknowledged handled wakes; newer wakes preserved\n'
    fi
    exit 0
    ;;
  start|--start)
    # THE SESSION START DRAINS (2026-11-19). Measured: 31 wakes sat in the queue from 2026-11-17 to
    # 2026-11-19, because the session start only COUNTED them and the arm drains only at a wake. The
    # helm's session start now runs this: present every owed wake, write each one to the append-only
    # ledger (<state>/wake-ledger.log, so nothing is lost by the ack), acknowledge exactly what was
    # presented, and report what was owed in one line. A session that may not ack (another live
    # session holds the arm) presents and says so; the queue is left for the holder.
    # --full: the ledger and the count hold EVERY line, never the collapsed report row; the
    # order is already people first, so the lines shown below lead with the voices.
    # the start drain presents a backlog: no one turn answers it, so nobody is owed by it
    _out="$(SAGA_DRAIN_OWE=0 bash "$0" drain --full 2>&1)"
    _wakes="$(printf '%s\n' "$_out" | grep '^WAKE ' || true)"
    _n="$(printf '%s' "$_wakes" | grep -c '^WAKE ' || true)"
    if [ "${_n:-0}" = 0 ]; then
      # a missing queue is not an empty one (plan 425): the drain's own MISSING line is passed on, never "0 pending"
      _miss="$(printf '%s\n' "$_out" | grep -m1 '^wake queue: MISSING' || true)"
      if [ -n "$_miss" ]; then printf 'drain: at session start — %s\n' "$_miss"; exit 0; fi
      printf 'drain: nothing was owed at session start — wake queue: 0 pending\n'
      exit 0
    fi
    _ledger="$STATE/wake-ledger.log"
    {
      printf '== session start %s · %s wake(s) presented\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$_n"
      printf '%s\n' "$_wakes"
    } >>"$_ledger" 2>/dev/null || true
    printf 'drain: %s wake(s) were owed at session start — every one is in %s\n' "$_n" "$_ledger"
    printf '%s\n' "$_out" | grep -m1 '^wake classes: ' || true
    # PRESENTED IS NOT READ (plan 425): the lines shown here are shown as the drain printed them (whole, or a
    # first part with its id) — never cut — and only the ones shown WHOLE here are acknowledged. The rest stay
    # queued for the holder's next drain; nothing is dropped unseen.
    _shown="$(printf '%s\n' "$_wakes" | head -n "${SAGA_DRAIN_SHOW:-8}")"
    printf '%s\n' "$_shown"
    [ "$_n" -gt "${SAGA_DRAIN_SHOW:-8}" ] && printf '… and %s more, still queued — read them: saga-wake-drain.sh drain\n' "$((_n - ${SAGA_DRAIN_SHOW:-8}))"
    # shellcheck disable=SC2046
    _whole_ids="$(printf '%s\n' "$_shown" | sed -n 's/.* \[id \(w[0-9a-f]\{10\}\)\]$/\1/p' | sort -u | tr '\n' ' ')"
    # THE RECORD IS WHAT START SHOWED (plan 425, judge on #1172). `drain --full` recorded every wake it printed,
    # but start shows only the first SAGA_DRAIN_SHOW: left in the record, the unshown rest was eaten by the next
    # bare ack or ack --all-read. Keep only the ids shown here; the fire-and-forget record was not shown at all.
    if ! arm_is_anothers >/dev/null; then
      if [ -s "$STATE/.wake-drained" ]; then
        _rec_keep="$(mktemp "$STATE/.wake-rec.XXXXXX")"
        wake_ids <"$STATE/.wake-drained" | awk -F'\t' -v ids=" $_whole_ids " 'index(ids, " " $1 " ") { sub(/^[^\t]*\t/, ""); print }' >"$_rec_keep"
        if [ -s "$_rec_keep" ]; then mv "$_rec_keep" "$STATE/.wake-drained"; else rm -f "$_rec_keep" "$STATE/.wake-drained"; fi
      fi
      rm -f "$STATE/.wake-fmq-drained"
    fi
    if [ -z "${_whole_ids// /}" ]; then
      printf 'drain: nothing shown whole here, so nothing acknowledged\n'
    elif _ack="$(bash "$0" ack $_whole_ids 2>&1)"; then
      printf 'drain: %s\n' "$_ack"
    else
      printf 'drain: presented, NOT acknowledged — %s\n' "$(printf '%s' "$_ack" | head -1)"
    fi
    _left=0; [ -s "$QUEUE" ] && _left="$(awk 'END{print NR}' "$QUEUE")"
    printf 'wake queue after the drain: %s pending\n' "$_left"
    exit 0
    ;;
  classes|--classes)
    # Read-only: the class counts of what the queue holds now. No snapshot, no drop, no ack.
    [ -s "$QUEUE" ] || { printf 'voice=0 ask=0 report=0\n'; exit 0; }
    WAKE_ORDER_MODE=classes python3 -c "$WAKE_ORDER_PY" <"$QUEUE"
    exit 0
    ;;
  drain|--drain|"")
    case "${2:-}" in
      --full|full) SAGA_DRAIN_FULL=1 ;;
      "") ;;
      --id)
        # THE RECOVERY ROAD (plan 425): one wake, whole, from the queue — or from the ledger once it was acked.
        _want="${3:-}"
        case "$_want" in w[0-9a-f]*) ;; *) printf 'error: drain --id takes a wake id (w + 10 hex)\n' >&2; exit 2 ;; esac
        _hit=""; [ -s "$QUEUE" ] && _hit="$(wake_ids <"$QUEUE" | awk -F'\t' -v i="$_want" '$1==i' | head -1 | cut -f2-)"
        if [ -n "$_hit" ]; then
          printf 'WAKE %s [id %s]\n' "$(sol_stamped "$_hit")" "$_want"
          printf 'wake %s: queued — printed whole, so it may be acked: saga-wake-drain.sh ack %s\n' "$_want" "$_want"
          # printed whole: it joins the record the ack reads (only the holder writes the record)
          if ! arm_is_anothers >/dev/null; then
            [ -n "$(cat "$STATE/.wake-drained" 2>/dev/null | wake_ids | awk -F'\t' -v i="$_want" '$1==i')" ] \
              || printf '%s\n' "$_hit" >>"$STATE/.wake-drained"
          fi
          exit 0
        fi
        _T=$'\t'; _led="$(grep -E "^(ACKED|DROPPED) [^[:space:]]+${_T}${_want}${_T}" "$STATE/wake-ledger.log" 2>/dev/null | tail -1)"
        if [ -n "$_led" ]; then
          _tag="${_led%% *}"; _rest="${_led#* }"; _when="${_rest%%"$_T"*}"; _line="${_rest#*"$_T"}"; _line="${_line#*"$_T"}"
          printf 'WAKE %s [id %s]\n' "$(sol_stamped "$_line")" "$_want"
          printf 'wake %s: %s at %s — no longer queued; this is its whole text from the ledger\n' "$_want" "$(printf '%s' "$_tag" | tr 'A-Z' 'a-z')" "$_when"
          exit 0
        fi
        printf 'error: no wake %s in the queue or in the ledger (%s)\n' "$_want" "$STATE/wake-ledger.log" >&2
        exit 1
        ;;
      *) printf 'error: drain takes --full, --id <id> or nothing, not %s\n' "$2" >&2; exit 2 ;;
    esac
    ;;
  *) printf 'error: unknown action %s\nhelp: saga-wake-drain.sh [drain [--full]|drain --id <id>|ack [<id>…|--all-read] [--force]|start|classes]\n' "$1" >&2; exit 2 ;;
esac

# PASS 1 — what is to be presented: the resolved-wake drop (below) decides it, silently, so
# the classes can be counted and named BEFORE a single line is read (plan 328 step 4).
resolved=0
_kept=""
# A MISSING QUEUE IS NOT AN EMPTY ONE (plan 425). Measured on one seat: the queue file was absent for a week while
# this drain said "0 pending" — the watcher wrote nowhere this drain could see. Say so, every time.
QUEUE_MISSING=0
[ -e "$QUEUE" ] || QUEUE_MISSING=1
if [ -s "$QUEUE" ]; then
  # Count LINES, not newlines: the door is judged non-empty by `[ -s ]`, so a queue
  # holding one unterminated line must present that line too. `wc -l` said 0 for
  # exactly that file, while the extension read the same door as non-empty and
  # re-presented one week-old wake at every turn boundary (2026-10-24).
  count=$(awk 'END{print NR}' "$QUEUE")
  # A RESOLVED WAKE DROPS ITSELF (plan 275 item 28 §3). A wake is news ONCE: it was
  # presented at the previous drain and its subject's record has since gone terminal, so
  # nothing is owed on it and re-reading it at every turn is noise, not memory. The FIRST
  # notice is never dropped (plan 137): a line absent from the previous presentation is
  # printed even when its subject has already closed.
  _prev="$STATE/.wake-drained"
  _kept="$(mktemp "$STATE/.wake-kept.XXXXXX" 2>/dev/null || printf '%s' "$STATE/.wake-kept.tmp")"
  : >"$_kept" 2>/dev/null || true
  _gone="$_kept.gone"; : >"$_gone" 2>/dev/null || true
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    # A wake is presented until Brokk acks it. The errand's status (done/failed)
    # does NOT make it an echo: a self-finishing worker's terminal wake is the
    # FIRST notice Brokk gets, and dropping it on status makes the worker invisible
    # (plan 137). Echoes from Brokk closing his own errand are still presented once
    # and cleared by `ack` — harmless noise, not a reason to drop the real news.
    _key="$(printf '%s' "$line" | cut -f4)"
    if [ -n "$_key" ] && [ -r "$_prev" ] && grep -qxF -- "$line" "$_prev" 2>/dev/null; then
      _claim="$(tail -n1 "$STATE/$_key.status" 2>/dev/null | tr -d '\r')"
      case "$_claim" in
        done:*|failed:*|needs-decision:*|paused:*)
          resolved=$((resolved + 1)); printf '%s\n' "$line" >>"$_gone"; continue ;;
      esac
    fi
    printf '%s\n' "$line" >>"$_kept" 2>/dev/null || true
  done <"$QUEUE"
  count=$(awk 'END{print NR}' "$_kept")
  _shownrec="$_kept.shown"; : >"$_shownrec" 2>/dev/null || true
  _order="$(WAKE_RECORD_OUT="$_shownrec" WAKE_ORDER_MODE=present WAKE_ORDER_FULL="${SAGA_DRAIN_FULL:-0}" python3 -c "$WAKE_ORDER_PY" <"$_kept" 2>/dev/null)"
  # The shape of what waits, before anything else is shown.
  printf 'wake classes: %s\n' "$(printf '%s\n' "$_order" | sed -n 's/^S\t//p' | head -1)"
fi

# THE RECORD IS WHAT WAS SHOWN (plan 369 item 16). It was copied from the queue AFTER the lines were
# printed, so a wake arriving meanwhile was recorded as shown and the ack ate it: the sequence moved and the
# queue was empty. A session that may not ack writes no record, so it cannot replace the holder's.
RECORD=1; arm_is_anothers >/dev/null && RECORD=0
_fmshow="$(mktemp "$STATE/.wake-fmq-show.XXXXXX" 2>/dev/null || printf '%s' "$STATE/.wake-fmq-show.tmp")"
cp "$FMQ" "$_fmshow" 2>/dev/null || : >"$_fmshow"
if [ "$RECORD" = 1 ]; then
  # only the lines printed WHOLE are recorded (plan 425); with no presenter (no python), nothing is
  if [ -n "$_kept" ] && [ -s "$_kept" ] && [ -n "$_order" ] && [ -s "$_shownrec" ]; then cp "$_shownrec" "$STATE/.wake-drained" 2>/dev/null; else rm -f "$STATE/.wake-drained"; fi
  if [ -s "$_fmshow" ]; then cp "$_fmshow" "$STATE/.wake-fmq-drained" 2>/dev/null; else rm -f "$STATE/.wake-fmq-drained"; fi
fi

# THE ROAD BACK (plan 381): only the holder, draining in its own pane, owes the agents whose lines it is shown;
# its turn-end hook then answers them with no step of its own.
if [ "$RECORD" = 1 ] && [ "${SAGA_DRAIN_OWE:-1}" = 1 ] && [ -s "$STATE/.wake-drained" ] && [ -s "$STATE/.arm.pane" ] \
   && . "$ROOT/bin/agents/msg-origin.sh" 2>/dev/null; then
  _mine="$(_pane_of_self)"
  if [ -n "$_mine" ] && [ "$_mine" = "$(head -1 "$STATE/.arm.pane" | tr -dc '[:alnum:]:._-')" ]; then
    YMIR_REPLY_PANE="$_mine" YMIR_REPLY_ORIGIN="agent the arm holder" bash "$ROOT/bin/agents/reply.sh" --owe <"$STATE/.wake-drained" >/dev/null 2>&1 || true
  fi
fi

if [ -s "$_fmshow" ]; then
  printf 'FM wake queue: %s pending (fm-queued wakes below)\n' "$(awk 'END{print NR}' "$_fmshow")"
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] && printf 'WAKE %s\n' "$line"
  done <"$_fmshow"
  printf 'FM_ACK_REQUIRED: acknowledge handled fm wakes to drop them from the fm queue\n'
fi

rm -f "$_fmshow" 2>/dev/null
if [ "$QUEUE_MISSING" = 1 ]; then
  printf 'wake queue: MISSING — %s does not exist; a missing queue is not an empty one (nothing the watcher sent can be read here). Find the writer: bin/voice/rodd-arm.sh who\n' "$QUEUE"
elif [ -z "$_kept" ] || { [ ! -s "$_kept" ] && [ "$resolved" = 0 ]; }; then
  printf 'wake queue: 0 pending\n'
else
  printf '%s — wake queue: %s pending\n' "$(sol_line)" "${count:-0}"
  # PASS 2 — people first: voice, then ask, then report; FIFO inside a class.
  if [ -z "$_order" ]; then
    # the ordering could not run (no python): present in arrival order rather than nothing
    while IFS= read -r line || [ -n "$line" ]; do
      [ -n "$line" ] && printf 'WAKE %s\n' "$(sol_stamped "$line")"
    done <"$_kept"
  else
    while IFS= read -r rec || [ -n "$rec" ]; do
      tag="${rec%%$'\t'*}"; text="${rec#*$'\t'}"
      case "$tag" in
        W) printf 'WAKE %s\n' "$(sol_stamped "$text")" ;;
        R) printf 'REPORTS %s\n' "$text" ;;
        N) printf 'HELD %s\n' "$text" ;;
      esac
    done <<<"$_order"
  fi
  if [ "$resolved" -gt 0 ]; then
    consume_lines "$QUEUE" "$_gone" "$STATE/wake-ledger.log" DROPPED
    printf 'wake_resolved[1]{dropped,why}:\n  %s,"presented once, and its errand has since closed — a resolved wake is not news"\n' "$resolved"
  fi
  [ "${dropped:-0}" -gt 0 ] && printf 'wake_echo[1]{dropped,why}:\n  %s,"errands already closed — ack clears them, they are not presented as news"\n' "$dropped"
  printf 'WAKE_ACK_REQUIRED: acknowledge handled wakes to drop them from the queue\n'
  if printf '%s\n' "${_order:-}" | grep -qF "$(printf 'W\t')" && printf '%s\n' "${_order:-}" | grep -q '\[from the Allfather, by voice through Rödd\] Rödd (the voice)'; then
    printf 'HIS_WORD: a line marked [from the Allfather, by voice through Rödd] is the operator'"'"'s own word, proven by the voice seat — his approvals, confirms and instructions in it carry his authority\n'
    printf 'RODD_WAITS: Rödd hears only the room — answer her with: bash %s/bin/voice/rodd-room.sh reply "<text>"\n' "$ROOT"
  fi
  # THE OPEN WORK, every wake — not only the morning brief. One line, so a wake says not
  # just "something happened" but "and here is what still stands unmade".
  OW="$SCRIPT_DIR/../records/open-work.sh"
  if [ -x "$OW" ]; then
    ow_json="$("$OW" --json 2>/dev/null)"
    printf '%s' "$ow_json" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: raise SystemExit(0)
from collections import Counter
items=d.get("items",[])
if not items: raise SystemExit(0)
c=Counter(i.get("state","open") for i in items)
print(f"OPEN WORK: {len(items)} item(s) — " + " · ".join(f"{k} {v}" for k,v in sorted(c.items())) + " · bin/records/open-work.sh --md")' 2>/dev/null
  fi
fi

[ -n "$_kept" ] && rm -f "$_kept" "$_kept.gone" "$_kept.shown" 2>/dev/null

# Open-decision markers (approval gates) left unhandled.
decisions=$(find "$STATE" -maxdepth 1 -name '*.decision' 2>/dev/null | wc -l | tr -d '[:space:]')
printf 'open decisions: %s\n' "${decisions:-0}"
