#!/usr/bin/env bash
# saga-wake-drain.sh — the arm hears people first (plan 328).
#
# Measured 2026-11-19 22:17: 22 wakes pending, drained in arrival order. Rödd's spoken line sat 17th
# behind sixteen errand reports and a colleague's mail sat 21st. These are the plan's "done means",
# each written through the REAL door that files the line (the state door with --class, the errand
# lib, the mail desk's nudge), and read back through the real drain.
# Fenced state: a temp dir, never the operator's queue.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DOOR="$ROOT/bin/time/saga-wake-drain.sh"
STATE_DOOR="$ROOT/bin/records/ymir-state.sh"
pass=0; fail=0
ok() { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2-}"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home/ymirhome"
export BROKK_STATE_OVERRIDE="$T/state" BROKK_MACHINE_STATE_DIR="$T/machine"
mkdir -p "$HOME" "$BROKK_STATE_OVERRIDE" "$BROKK_MACHINE_STATE_DIR"
Q="$BROKK_STATE_OVERRIDE/.wake-queue"
SUBJECT="your instance stays"

# ── the errand doors: nineteen reports and two questions, through eindri_queue_wake ─────────────
EINDRI_STATE="$BROKK_STATE_OVERRIDE"
# shellcheck source=/dev/null
. "$ROOT/bin/agents/eindri-wake-lib.sh"
for i in $(seq 1 10); do eindri_queue_wake "eindri r$i reported: report filed at $T/r$i.md" report; done
eindri_queue_wake "eindri q1 QUESTION: $T/q1.md — answer with bin/agents/eindri-send.sh q1 \"…\"" ask
for i in $(seq 11 19); do eindri_queue_wake "eindri r$i reported: report filed at $T/r$i.md" report; done
# an OLD, unmarked question (written before plan 328) is still an ask
printf '2026-11-19 18:27 CET — eindri q2 QUESTION: %s/q2.md — answer with bin/agents/eindri-send.sh q2 "…"\n' "$T" >>"$Q"

grep -q $'\tclass=report$' "$Q" && ok "the errand door writes class=report" || bad "the errand door writes class=report" "$(head -1 "$Q")"
grep -q $'q1 QUESTION.*\tclass=ask$' "$Q" && ok "the errand door writes class=ask for a question" || bad "the errand door writes class=ask" "$(grep q1 "$Q")"

# ── the mail desk, through its own nudge (its queue pointed into the fence) ─────────────────────
PYTHONPATH="$ROOT/bin/mail" python3 - "$Q" "$SUBJECT" <<'PY' 2>"$T/mail.err" || true
import sys
from pathlib import Path
import gna_notify
gna_notify.local_queue = lambda: Path(sys.argv[1])
said, detail = gna_notify.nudge("mail: 1 new — question · a colleague · " + sys.argv[2] + " (id abc)")
print("mail nudge:", said, detail, file=sys.stderr)
PY
if grep -q $'^mail: 1 new.*\tclass=voice$' "$Q"; then ok "the mail desk writes class=voice"
else bad "the mail desk writes class=voice" "$(cat "$T/mail.err") · $(grep '^mail' "$Q")"
  # keep the remaining proofs honest even when the desk's imports are absent on this machine
  printf 'mail: 1 new — question · a colleague · %s (id abc)\tclass=voice\n' "$SUBJECT" >>"$Q"; fi

# ── Rödd's voice, posted LAST, through the state door the tell uses ─────────────────────────────
# her lines are hers by the voice seat's proof (bin/voice/voice_word.py): a throwaway seat files it
export YMIR_VOICE_KEY="$T/voice-key" YMIR_VOICE_SIGNERS="$T/voice-signers" XDG_STATE_HOME="$T/xdg"
python3 "$ROOT/bin/voice/voice_word.py" enroll >/dev/null
her() { python3 "$ROOT/bin/voice/voice_word.py" keep "$BROKK_STATE_OVERRIDE" "$1" "$(python3 "$ROOT/bin/voice/voice_word.py" sign "$1")"; }
her "todo_add failed writing the list"; her "todo_add failed"
"$STATE_DOOR" queue append signal rodd-1 "Rödd (the voice) to the arm holder: todo_add failed writing the list" \
  --queue "$Q" --class voice >/dev/null 2>&1 || bad "the state door takes --class voice" "rc=$?"
tail -n1 "$Q" | grep -q $'\tclass=voice$' && ok "the state door writes the class as a trailing field" \
  || bad "the state door writes the class as a trailing field" "$(tail -n1 "$Q" | cat -A)"
[ "$(tail -n1 "$Q" | cut -f5)" = "Rödd (the voice) to the arm holder: todo_add failed writing the list" ] \
  && ok "the payload field is untouched by the class" || bad "the payload field is untouched by the class" "$(tail -n1 "$Q" | cut -f5)"

[ "$(awk 'END{print NR}' "$Q")" = 23 ] && ok "23 lines queued (19 reports · 2 asks · 2 voices)" || bad "23 lines queued" "$(awk 'END{print NR}' "$Q")"

# ── the drain ───────────────────────────────────────────────────────────────────────────────────
out="$(bash "$DOOR" drain 2>&1)"
first="$(printf '%s\n' "$out" | head -1)"
[ "$first" = "wake classes: voice 2 · ask 2 · report 19" ] && ok "the summary line is printed first" \
  || bad "the summary line is printed first" "$first"

wakes="$(printf '%s\n' "$out" | grep -E '^(WAKE|REPORTS) ')"
pos() { printf '%s\n' "$wakes" | grep -n -m1 -- "$1" | cut -d: -f1; }
p_rodd="$(pos 'Rödd (the voice)')"; p_mail="$(pos 'mail: 1 new')"
p_q1="$(pos 'q1 QUESTION')"; p_q2="$(pos 'q2 QUESTION')"; p_rep="$(pos '^REPORTS ')"
[ "${p_rodd:-99}" -le 2 ] && ok "a voice line posted after nineteen reports is presented before them (position $p_rodd)" \
  || bad "a voice line posted last is presented first" "position ${p_rodd:-none} · $wakes"
[ "${p_mail:-99}" -le 2 ] && ok "the mail is presented with the voice lines" || bad "the mail is presented with the voice lines" "position ${p_mail:-none}"
[ "${p_q1:-99}" -lt "${p_rep:-0}" ] && [ "${p_q2:-99}" -lt "${p_rep:-0}" ] && [ "${p_q1:-0}" -gt 2 ] \
  && ok "a question is never behind a report, and never ahead of a voice" || bad "question order" "q1=$p_q1 q2=$p_q2 reports=$p_rep"
[ "${p_q1:-0}" -lt "${p_q2:-0}" ] && ok "FIFO inside a class (q1 was filed before q2)" || bad "FIFO inside a class" "q1=$p_q1 q2=$p_q2"
if printf '%s\n' "$wakes" | grep -q 'class='; then bad "the class tail is never shown" "$(printf '%s\n' "$wakes" | grep class=)"
else ok "the class tail is never shown"; fi

rep="$(printf '%s\n' "$wakes" | grep '^REPORTS ')"
[ "$(printf '%s\n' "$rep" | grep -c .)" = 1 ] && ok "nineteen reports show as ONE line" || bad "nineteen reports show as one line" "$rep"
case "$rep" in "REPORTS 19 "*) ok "the collapsed line carries the count" ;; *) bad "the collapsed line carries the count" "$rep" ;; esac
miss=""; for i in $(seq 1 19); do case "$rep" in *" r$i,"*|*" r$i ·"*) ;; *) miss="$miss r$i" ;; esac; done
[ -z "$miss" ] && ok "the collapsed line names every id" || bad "the collapsed line names every id" "missing:$miss · $rep"
[ "$(printf '%s\n' "$wakes" | grep -c 'reported: report filed')" = 0 ] && ok "no report is printed loose beside the count" \
  || bad "no report is printed loose" "$(printf '%s\n' "$wakes" | grep -c 'reported:')"

full="$(bash "$DOOR" drain --full 2>&1)"
[ "$(printf '%s\n' "$full" | grep -c '^WAKE .*reported: report filed')" = 19 ] && ok "--full opens every report as its own line" \
  || bad "--full opens every report" "$(printf '%s\n' "$full" | grep -c '^WAKE .*reported:')"
if printf '%s\n' "$full" | grep -q '^REPORTS '; then bad "--full collapses nothing"; else ok "--full collapses nothing"; fi

cls="$(bash "$DOOR" classes 2>&1)"
[ "$cls" = "voice=2 ask=2 report=19" ] && ok "classes answers one machine row" || bad "classes answers one machine row" "$cls"

# ── the ack: only what was printed WHOLE leaves, a later one stays (plan 425) ─────────────────────
# Plan 328 let the ack consume collapsed reports too ("presentation only"). Plan 425 overturns that: a
# collapsed row prints no wake, so `ack --all-read` cannot drop it; `drain --full` opens it, then it is ackable.
bash "$DOOR" drain >/dev/null 2>&1
eindri_queue_wake "eindri late reported: report filed after the drain" report
bash "$DOOR" ack --all-read >/dev/null 2>&1
[ "$(awk 'END{print NR}' "$Q")" = 20 ] && ok "ack --all-read drops the four wakes shown whole, no collapsed report, not the late one" \
  || bad "ack --all-read drops only what was shown whole" "$(awk 'END{print NR}' "$Q") line(s) left"
grep -v 'eindri late reported' "$Q" > "$Q.keep"; grep 'eindri late reported' "$Q" > "$Q.late"; mv "$Q.keep" "$Q"
bash "$DOOR" drain --full >/dev/null 2>&1
cat "$Q.late" >> "$Q"; rm -f "$Q.late"
bash "$DOOR" ack --all-read >/dev/null 2>&1
[ "$(awk 'END{print NR}' "$Q")" = 1 ] && grep -q 'eindri late reported' "$Q" \
  && ok "once opened with drain --full, the nineteen reports are acked and the late one stays" \
  || bad "the opened reports are acked" "$(cat "$Q" 2>/dev/null)"

# the ack is a multiset diff: three identical copies printed whole leave, a fourth filed after the drain stays
: >"$Q"
# written straight to the queue: the errand door folds same words into one wake, other writers do not.
# Opened with --full (plan 425): only what was printed whole is ackable.
for i in 1 2 3; do printf 'eindri dup reported: report filed\tclass=report\n' >>"$Q"; done
bash "$DOOR" drain --full >/dev/null 2>&1
eindri_queue_wake "eindri dup reported: report filed" report
bash "$DOOR" ack >/dev/null 2>&1
[ "$(awk 'END{print NR}' "$Q")" = 1 ] && ok "the ack is a multiset diff: three copies shown whole leave, the fourth stays" \
  || bad "the ack is a multiset diff" "$(awk 'END{print NR}' "$Q") line(s) left"

# ── the errand door and the drain: same words are one wake only while unshown ───────────────────
: >"$Q"; rm -f "$BROKK_STATE_OVERRIDE/.wake-drained"
eindri_queue_wake "eindri same reported: report filed" report
eindri_queue_wake "eindri same reported: report filed" report
[ "$(awk 'END{print NR}' "$Q")" = 1 ] && ok "the same words still unshown are one wake" \
  || bad "unshown words are queued once" "$(cat "$Q")"
bash "$DOOR" drain >/dev/null 2>&1
eindri_queue_wake "eindri same reported: report filed" report
eindri_queue_wake "eindri same reported: report filed" report
[ "$(awk 'END{print NR}' "$Q")" = 2 ] && ok "after the drain the same words are queued once more" \
  || bad "a shown line does not swallow a new wake" "$(cat "$Q")"
bash "$DOOR" ack >/dev/null 2>&1
[ "$(awk 'END{print NR}' "$Q")" = 1 ] && grep -q 'eindri same reported' "$Q" \
  && ok "the wake filed between drain and ack survives the ack" || bad "the late same-words wake is lost" "$(cat "$Q")"

# ── old, unmarked lines are classed by their source ─────────────────────────────────────────────
: >"$Q"
printf '2026-11-19 13:26 CET — eindri a1 reported: report filed at x\n' >>"$Q"
printf '1795091210\t104\tsignal\trodd-1\tagent a1 to the arm holder: a1 done: merged\n' >>"$Q"
printf '1795107892\t107\tsignal\trodd-2\tRödd (the voice) to the arm holder: todo_add failed\n' >>"$Q"
printf 'mail: 15 new — question from a colleague: %s\n' "$SUBJECT" >>"$Q"
printf '2026-11-19 16:20 CET — eindri w reported: needs-decision: rebuild or cut\n' >>"$Q"
cls="$(bash "$DOOR" classes 2>&1)"
[ "$cls" = "voice=2 ask=1 report=2" ] && ok "unmarked lines are classed by source (Rödd and mail voice, needs-decision ask, errands report)" \
  || bad "unmarked lines are classed by source" "$cls"
# a lone report is shown whole, never folded into a row of one
: >"$Q"; eindri_queue_wake "eindri solo reported: report filed" report
out="$(bash "$DOOR" drain 2>&1)"
printf '%s\n' "$out" | grep -q '^WAKE .*solo reported' && ok "a lone report is shown whole" || bad "a lone report is shown whole" "$out"

# ── the drain is the receipt (plan 410): an acked wake with a veil id is RECEIVED, never ACCEPTED ─
export VEIL_STATE="$BROKK_STATE_OVERRIDE/veil" VEIL_DRAIN_SYNC=1 VEIL_TELL_DOOR=/bin/true VEIL_PANE_DOOR=/bin/true
export VEIL_REPLY_DOOR="$T/reply-door" YMIR_STATE_DIR="$BROKK_STATE_OVERRIDE" LANDING_GH=/bin/false
printf '#!/usr/bin/env bash\necho "$*" >>"%s/reply.log"\n' "$T" >"$VEIL_REPLY_DOOR"; chmod +x "$VEIL_REPLY_DOOR"
V="$ROOT/bin/agents/veil.sh"
mkdir -p "$BROKK_STATE_OVERRIDE/eindri-reports"
printf '## Record\n\ncommit: abc123def work\nbranch: eindri/v1\nrepo: %s/none\nwhere: local only\n' "$T" >"$BROKK_STATE_OVERRIDE/eindri-reports/v1.md"
vsend() { "$V" send --queued --reply-to herdr:w1:p1 --from "agent $1" "done" | sed -n '2s/^  "\([^"]*\)".*/\1/p'; }
v1="$(vsend v1)"; v2="$(vsend v2)"; v3="$(vsend v3)"; late="$(vsend late)"
: >"$Q"; rm -f "$BROKK_STATE_OVERRIDE/.wake-drained"
for p in "v1 $v1" "v2 $v2" "v3 $v3"; do eindri_queue_wake "eindri ${p% *} reported: done [veil ${p#* } — answer]" report; done
bash "$DOOR" drain >/dev/null 2>&1
"$V" status "$v1" | grep -q '"UNRECEIVED"' && ok "a drain that has not acked receipts nothing" || bad "receipted before ack" "$("$V" status "$v1")"
# a collapsed report row is not printed whole, so a bare ack leaves it queued (plan 425) and receipts none of it
bash "$DOOR" ack >/dev/null 2>&1
"$V" status "$v2" | grep -q '"UNRECEIVED"' && ok "a collapsed report row a bare ack left queued is not receipted" \
  || bad "a collapsed row was receipted" "$("$V" status "$v2")"
bash "$DOOR" drain --full >/dev/null 2>&1
eindri_queue_wake "eindri late reported: done [veil $late — answer]" report
bash "$DOOR" ack >/dev/null 2>&1
"$V" status "$v2" | grep -q '"RECEIVED"' && "$V" status "$v3" | grep -q '"RECEIVED"' \
  && ok "the ack records RECEIVED for every veil id it acknowledged" || bad "ack receipts" "$("$V" status "$v2")"
grep -q '"by": "the arm holder", "note": "drained' "$VEIL_STATE/ledger.jsonl" && ok "by the arm holder, with the drain as the note" || bad "receipt note"
grep -q '"event": "accepted"' "$VEIL_STATE/ledger.jsonl" && bad "the drain accepted a build" || ok "a drain receipt is never ACCEPTED"
"$V" status "$late" | grep -q '"UNRECEIVED"' && ok "a wake that arrived after the drain is not receipted" || bad "late receipted"
"$V" owed | grep -q '"v1","eindri/v1"' && "$V" status "$v1" | grep -q '"OWED: PUSH"' \
  && ok "owed work stays owed after the receipt" || bad "owed lost" "$("$V" owed)"
[ ! -e "$T/reply.log" ] && ok "a drain receipt types into no pane" || bad "pane typed" "$(cat "$T/reply.log")"
# ack by id (plan 425) receipts exactly the ids it acknowledged, never the rest of the drain
va="$(vsend va)"; vb="$(vsend vb)"; : >"$Q"; rm -f "$BROKK_STATE_OVERRIDE/.wake-drained"
eindri_queue_wake "eindri va reported: done [veil $va — answer]" report
eindri_queue_wake "eindri vb reported: done [veil $vb — answer]" report
bash "$DOOR" drain --full >/dev/null 2>&1
wa="$(grep -F "$va" "$Q" | head -1 | python3 -c 'import hashlib,sys; print("w"+hashlib.sha1(sys.stdin.read().rstrip("\n").encode()).hexdigest()[:10])')"
bash "$DOOR" ack "$wa" >/dev/null 2>&1
"$V" status "$va" | grep -q '"RECEIVED"' && "$V" status "$vb" | grep -q '"UNRECEIVED"' \
  && ok "an ack by id receipts that wake's veil id and not the others" || bad "ack by id receipt" "$("$V" status "$va") $("$V" status "$vb")"
# --force drops a wake never printed whole, and receipts nothing: no drain took place
vc="$(vsend vc)"; : >"$Q"; rm -f "$BROKK_STATE_OVERRIDE/.wake-drained"
eindri_queue_wake "eindri vc reported: done [veil $vc — answer]" report
wc_id="$(grep -F "$vc" "$Q" | head -1 | python3 -c 'import hashlib,sys; print("w"+hashlib.sha1(sys.stdin.read().rstrip("\n").encode()).hexdigest()[:10])')"
_fout="$(bash "$DOOR" ack "$wc_id" --force 2>&1)"
printf '%s\n' "$_fout" | grep -q '^wake queue: FORCED ack' && [ ! -s "$Q" ] \
  && ok "a forced ack drops a wake never printed whole" || bad "forced ack did not drop the wake" "$_fout"
"$V" status "$vc" | grep -q '"UNRECEIVED"' && ok "a forced ack of a wake never printed whole receipts nothing" \
  || bad "a forced ack receipted a wake never printed whole" "$("$V" status "$vc")"
n="$(grep -c '"event": "received"' "$VEIL_STATE/ledger.jsonl")"
# the override acks another holder's queue but is not the holder's receipt
: >"$Q"; printf 'state=%s\n' "$BROKK_STATE_OVERRIDE" >"$BROKK_STATE_OVERRIDE/.arm.lease"
sleep 60 & other=$!
printf '%s\n' "$other" >"$BROKK_STATE_OVERRIDE/.lock"
if [ "$(bash "$ROOT/bin/records/ymir-state.sh" lock owner 2>/dev/null | tr -d '[:space:]')" = "$other" ]; then
  eindri_queue_wake "eindri late reported: done [veil $late — answer]" report
  YMIR_ACK_ANY=1 bash "$DOOR" drain >/dev/null 2>&1; YMIR_ACK_ANY=1 bash "$DOOR" ack >/dev/null 2>&1
  [ "$(grep -c '"event": "received"' "$VEIL_STATE/ledger.jsonl")" = "$n" ] && ok "YMIR_ACK_ANY from another session receipts nothing" || bad "override receipted"
else
  printf '  skip the override case: the lock owner could not be faked here\n'
fi
kill "$other" 2>/dev/null; rm -f "$BROKK_STATE_OVERRIDE/.arm.lease" "$BROKK_STATE_OVERRIDE/.lock"

# ── plan 344 phase 1: a CRITICAL alarm is counted, so the watcher can steer it ──────────────────
: >"$Q"
printf '2026-11-21T01:00:00Z notify garmr CRITICAL a protected file was opened\n' >>"$Q"
printf '2026-11-21T01:00:01Z notify nornir HIGH a cron job failed\n' >>"$Q"
printf 'eindri r1 reported: the word CRITICAL sits in its summary\tclass=report\n' >>"$Q"
cls="$(bash "$DOOR" classes 2>&1)"
[ "$cls" = "voice=0 ask=0 report=3 critical=1" ] && ok "classes counts a CRITICAL notice, and no report that merely says the word" \
  || bad "classes counts a CRITICAL notice" "$cls"

printf 'saga-wake-drain-classes: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
