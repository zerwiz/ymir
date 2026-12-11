#!/usr/bin/env bash
# test_eindri_send.sh — the safe sender's three laws, with a stubbed herdr and a fence.
#
# Plan 293 part 5 (2026-11-14). Every case here was measured in the hall that day:
#   * a brief typed into a box that already holds the operator's words (the runbook's paragraph);
#   * a prompt that never landed, and the resend that rescued it;
#   * a prompt that DID land while `agent get` still said idle — three workers read `idle` with a
#     spinner on screen, the helm resent, and each got two briefs. That is why a resend asks the
#     SCREEN as well, and why this test would fail if the screen check were removed;
#   * a far machine on herdr 0.7.x, where the road is `agent send` and then `pane send-keys Enter`.
#
# Nothing real is touched: a throwaway HOME (so the fleet registry is an invented one), a
# stubbed `herdr` and a stubbed `ssh` on PATH, and no live pane is ever read or written.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/agents/eindri-send.sh"
[ -x "$DOOR" ] || { printf 'FAIL no %s\n' "$DOOR"; exit 1; }

ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state"
mkdir -p "$HOME/hodd/data" "$T/bin" "$T/stub"
export STUB_DIR="$T/stub"
# the arm's note is fenced too (judge of PR #1038, third round): the door's fallback reads $STATE/.arm.pane, and
# without this it read the LIVE seat's note, so a run on a seat whose helm stands in w1:p1 went 49/3
export YMIR_STATE_DIR="$T/state"; mkdir -p "$YMIR_STATE_DIR"
unset BROKK_STATE_OVERRIDE BROKK_HELM_STATE
export EINDRI_SEND_WAIT=0          # the wait is the door's, and it is proven by the state it reads

# ── the invented fleet registry (never a machine of the house) ────────────────────────
cat >"$HOME/hodd/data/fleet.json" <<'JSON'
{"hosts": {"faraway": {"roles": ["heart"], "user": "faruser", "tailnet": "faraway.example"}}}
JSON

# ── the stubs ─────────────────────────────────────────────────────────────────────────
cat >"$T/bin/herdr" <<'STUB'
#!/usr/bin/env bash
S="${STUB_DIR:?}"
case "${1:-} ${2:-}" in
  "agent --help") cat "$S/help.txt" ;;
  "agent get")
    # A PANE ID ALWAYS CARRIES A COLON (w1:p1). A target without one is not a pane at all — that is
    # what herdr answered on 2026-11-20 with `agent_not_found` when it was handed an errand id, and
    # the stub says the same so the door's resolution can be proved.
    case "${3:-}" in *:*) ;; *) printf '{"error":{"code":"agent_not_found","message":"no agent with that name"}}\n'; exit 1 ;; esac
    [ -f "$S/noagent" ] && { printf '{"error":{"message":"no agent in that pane"}}\n'; exit 1; }
    printf '{"result":{"agent":{"agent":"pi","agent_status":"%s","pane_id":"%s"}}}\n' \
      "$(cat "$S/status" 2>/dev/null || echo unknown)" "${3:-}" ;;
  "agent prompt")
    printf 'prompt\t%s\n' "${4:-}" >>"$S/sent.log"
    # a prompt that arrives while the harness is still starting is TYPED and never submitted:
    # the box then holds it, there is no spinner, and `agent get` still says idle.
    [ -f "$S/typed-after-prompt" ] && cp "$S/pane-typed.txt" "$S/pane.txt"
    exit 0 ;;
  "agent send")    printf 'send\t%s\n'   "${4:-}" >>"$S/sent.log" ;;
  "pane send-keys") printf 'enter\t%s\n' "${3:-}" >>"$S/sent.log" ;;
  "pane read")     cat "$S/pane.txt" ;;
  *) exit 0 ;;
esac
STUB

cat >"$T/bin/ssh" <<'STUB'
#!/usr/bin/env bash
# ssh <opts…> <dest> "<command>" — this stub runs the far command HERE, which is what makes the
# remote road testable at all: the same words, the same verb probe, the same stub herdr.
printf '%s\n' "${!#}" >>"${STUB_DIR:?}/ssh.log"
eval "${!#}"
STUB
chmod +x "$T/bin/herdr" "$T/bin/ssh"

# ── the ARM, stubbed (judge of PR #1038, item 3) ─────────────────────────────────────
# The judge showed the queue fallback firing for EVERY pane: a worker's line landed in the holder's
# queue with exit 0 and bin/agents/eindri-answer.sh then marked a question answered that the worker
# never heard. So the door now asks which pane is the holder's (bin/fleet/arm-holder-pane.sh) and only
# that pane may take the queue. Both doors are stubbed here, so no case depends on whether THIS machine
# happens to hold an arm, a worker, or nothing at all — the state the judge's 33/2 run tripped over.
cat >"$T/bin/arm-holder" <<'STUB'
#!/usr/bin/env bash
cat "${STUB_DIR:?}/holder-pane" 2>/dev/null || printf 'not-found\n'
STUB
cat >"$T/bin/arm-door" <<'STUB'
#!/usr/bin/env bash
S="${STUB_DIR:?}"
printf 'tell\t%s\n' "$*" >>"$S/arm.log"
exit "$(cat "$S/arm-rc" 2>/dev/null || echo 0)"
STUB
chmod +x "$T/bin/arm-holder" "$T/bin/arm-door"

# herdr 0.9.x's verb list (the shape measured on this machine).
printf 'Commands:\n  list       List agents\n  prompt     Submit a prompt to an agent\n  send-keys  Send key presses to an agent\n' >"$T/stub/help.txt"

# ── the two box shapes, as measured on live panes (claude and pi) ────────────────────
R40="$(printf '─%.0s' $(seq 1 70))"
pi_box() {  # pi: the box is the region between the status separator and the rule beneath
  printf ' a transcript line\n── Elapsed 1.2s %s\n%s\n%s\n~/project (main)\n↑1k ↓2k R3M CH99%% $0.01 (auto)\nmesh: unconfigured\n' \
    "$(printf '─%.0s' $(seq 1 40))" "$1" "$R40"
}
claude_box() {  # claude: the box is bounded by two rules, and its prompt marker is ❯
  printf ' some transcript\n%s\n%s\n%s\n  ⏵⏵ auto mode on (shift+tab to cycle)\n' "$R40" "$1" "$R40"
}

# ── the door, fenced ─────────────────────────────────────────────────────────────────
send() {  # send <args…> — the door under the stub PATH and the throwaway home
  env PATH="$T/bin:$PATH" YMIR_FLEET_REGISTRY="$HOME/hodd/data/fleet.json" YMIR_MSG_FROM="agent test-helm (probe)" \
      EINDRI_SEND_HOLDER="$T/bin/arm-holder" EINDRI_SEND_ARM="$T/bin/arm-door" \
      bash "$DOOR" "$@" >"$T/out" 2>"$T/err"
  echo $?
}
reset() {
  : >"$T/stub/sent.log"; : >"$T/stub/ssh.log"; : >"$T/stub/arm.log"
  printf 'working\n' >"$T/stub/status"; rm -f "$T/stub/noagent"
  printf 'not-found\n' >"$T/stub/holder-pane"; printf '0\n' >"$T/stub/arm-rc"
  printf 'Commands:\n  list       List agents\n  prompt     Submit a prompt to an agent\n  send-keys  Send key presses to an agent\n' >"$T/stub/help.txt"
}

# ── 1. an empty box, a worker that goes working → one send, and it carries the stamp ──
reset; pi_box '' >"$T/stub/pane.txt"
rc="$(send w1:p1 'the brief')"
if [ "$rc" = 0 ]; then good 'delivers to a worker whose box is empty (pi shape)'; else bad 'delivers to a worker whose box is empty (pi shape)' "rc=$rc $(head -3 "$T/err")"; fi
if [ "$(grep -c '^prompt' "$T/stub/sent.log")" = 1 ]; then good 'exactly one prompt was sent'; else bad 'exactly one prompt was sent' "$(cat "$T/stub/sent.log")"; fi
if grep -q '^prompt	\[from ' "$T/stub/sent.log"; then good 'the line carries its origin stamp'; else bad 'the line carries its origin stamp' "$(cat "$T/stub/sent.log")"; fi
grep -q '"working","no"' "$T/out" && good 'the row says working, no resend' || bad 'the row says working, no resend' "$(cat "$T/out")"

# ── 2. the box already holds text → REFUSED, and nothing is typed or cleared ─────────
for shape in pi claude; do
  reset
  if [ "$shape" = pi ]; then pi_box "the operator's half-written sentence" >"$T/stub/pane.txt"
  else claude_box '❯ the operator is mid-sentence' >"$T/stub/pane.txt"; fi
  rc="$(send w1:p1 'the brief')"
  if [ "$rc" = 3 ]; then good "refuses a $shape box that already holds text"; else bad "refuses a $shape box that already holds text" "rc=$rc $(head -2 "$T/err")"; fi
  if [ ! -s "$T/stub/sent.log" ]; then good "nothing was sent into the $shape box"; else bad "nothing was sent into the $shape box" "$(cat "$T/stub/sent.log")"; fi
  grep -q 'nothing was cleared' "$T/err" && good "the refusal says it cleared nothing ($shape)" || bad "the refusal says it cleared nothing ($shape)" "$(head -3 "$T/err")"
done

# ── 2b. a full box on a WORKER's pane is a REFUSAL — the queue is the HOLDER's wire only ──
# The judge of PR #1038 (item 1): the fallback fired for every pane, so a worker's, a stall's or an
# answer's line landed in the holder's own queue with exit 0, and eindri-answer.sh read that 0 as
# "spoken in the worker's pane" and marked the question answered. A worker's box is refused, full stop.
reset; pi_box "the operator's half-written sentence" >"$T/stub/pane.txt"
printf 'w9:p5\n' >"$T/stub/holder-pane"          # the arm holder stands in ANOTHER pane
rc="$(send w1:p1 'the brief')"
if [ "$rc" = 3 ]; then good 'a worker pane with a full box is refused, not queued to the holder'
else bad 'a worker pane with a full box is refused, not queued to the holder' "rc=$rc $(head -2 "$T/err")"; fi
[ ! -s "$T/stub/arm.log" ] && good 'and the holder'"'"'s wake queue was never written' \
  || bad 'and the holder'"'"'s wake queue was never written' "$(cat "$T/stub/arm.log")"
[ ! -s "$T/stub/sent.log" ] && good 'and nothing was typed into the worker'"'"'s box' \
  || bad 'and nothing was typed into the worker'"'"'s box' "$(cat "$T/stub/sent.log")"
grep -q 'is not the arm holder' "$T/err" && good 'the refusal says why the queue was not taken' \
  || bad 'the refusal says why the queue was not taken' "$(head -4 "$T/err")"

# ── 2c. a full box on the HOLDER's OWN pane → the queue, and a row that keeps its word ──
# The Allfather's road for this: refusing to clear is right, refusing to DELIVER is not. The row is the
# documented TOON — target is what the caller named, the machine is named, road=wake-queue, state=queued.
reset; pi_box "words someone else left unsent" >"$T/stub/pane.txt"
printf 'w1:p1\n' >"$T/stub/holder-pane"
rc="$(send w1:p1 'the verdict')"
if [ "$rc" = 0 ]; then good 'the holder'"'"'s own full box is delivered by its wake queue' \
  else bad 'the holder'"'"'s own full box is delivered by its wake queue' "rc=$rc $(head -3 "$T/err")"; fi
[ "$(grep -c '^tell' "$T/stub/arm.log")" = 1 ] && good 'the queue took exactly one line' \
  || bad 'the queue took exactly one line' "$(cat "$T/stub/arm.log")"
grep -qF '"w1:p1","this machine","w1:p1","text","wake-queue","yes","queued","no"' "$T/out" \
  && good 'the queued row is the documented TOON: target, machine, pane, road, sent, state' \
  || bad 'the queued row is the documented TOON: target, machine, pane, road, sent, state' "$(cat "$T/out")"
[ "$(sed -n '2p' "$T/out" | cut -d'"' -f2)" = 'w1:p1' ] && good 'the row'"'"'s target is the pane the caller named' \
  || bad 'the row'"'"'s target is the pane the caller named' "$(cat "$T/out")"
[ ! -s "$T/stub/sent.log" ] && good 'and the box still keeps its words — nothing was typed' \
  || bad 'and the box still keeps its words — nothing was typed' "$(cat "$T/stub/sent.log")"
grep -q 'nothing was cleared' "$T/err" && good 'and the refusal to clear is still said' \
  || bad 'and the refusal to clear is still said' "$(head -3 "$T/err")"

# an errand id named as the target is reported as IT, not as the pane it resolved to
reset; pi_box "words in the box" >"$T/stub/pane.txt"
printf 'w1:p1\n' >"$T/stub/holder-pane"
mkdir -p "$HOME/state"; printf 'id=holder-errand\nseat_pane=w1:p1\n' >"$HOME/state/holder-errand.meta"
rc="$(send holder-errand 'the verdict')"
[ "$(sed -n '2p' "$T/out" | cut -d'"' -f2)" = 'holder-errand' ] \
  && good 'a queued row names the errand the caller gave, not only its pane' \
  || bad 'a queued row names the errand the caller gave, not only its pane' "rc=$rc $(cat "$T/out") $(head -4 "$T/err")"
rm -f "$HOME/state/holder-errand.meta"

# ── 2d. the holder's box is full AND the arm refuses → exit 3, nothing claimed ────────
reset; pi_box "words in the box" >"$T/stub/pane.txt"
printf 'w1:p1\n' >"$T/stub/holder-pane"; printf '3\n' >"$T/stub/arm-rc"
rc="$(send w1:p1 'the verdict')"
if [ "$rc" = 3 ]; then good 'a queue that refuses leaves the door at exit 3 (no false green)' \
  else bad 'a queue that refuses leaves the door at exit 3 (no false green)' "rc=$rc $(head -3 "$T/err")"; fi
grep -q 'did not take it either' "$T/err" && good 'and it says the queue refused it too' \
  || bad 'and it says the queue refused it too' "$(head -4 "$T/err")"
[ ! -s "$T/stub/sent.log" ] && good 'and nothing was typed into the holder'"'"'s box' \
  || bad 'and nothing was typed into the holder'"'"'s box' "$(cat "$T/stub/sent.log")"

# ── 2d2. the holder door says not-found, the arm's note names the target → still exit 3, nothing queued ──
# A not-found from the door is its answer, not a gap for a stale note to fill (judge of PR #1038, third round).
reset; pi_box "words in the box" >"$T/stub/pane.txt"
printf 'not-found\n' >"$T/stub/holder-pane"; printf 'w1:p1\n' >"$YMIR_STATE_DIR/.arm.pane"
rc="$(send w1:p1 'the verdict')"
if [ "$rc" = 3 ]; then good 'a door that says not-found is not overruled by a stale arm note' \
  else bad 'a door that says not-found is not overruled by a stale arm note' "rc=$rc $(head -3 "$T/err")"; fi
[ ! -s "$T/stub/arm.log" ] && good 'and nothing was queued on the note'"'"'s word' \
  || bad 'and nothing was queued on the note'"'"'s word' "$(cat "$T/stub/arm.log")"
rm -f "$YMIR_STATE_DIR/.arm.pane"

# ── 2e. a full box on ANOTHER MACHINE is never queued to THIS arm (judge item 2) ──────
# The stub holder names w1:p1 and the far pane is also w1:p1: if the remote guard were removed, this
# case would queue a far machine'"'"'s line into this machine'"'"'s queue — which is exactly the bug.
reset; pi_box "words in the far box" >"$T/stub/pane.txt"
printf 'w1:p1\n' >"$T/stub/holder-pane"
rc="$(send faraway:w1:p1 'the verdict')"
if [ "$rc" = 3 ]; then good 'a full box on another machine is refused here, not queued locally' \
  else bad 'a full box on another machine is refused here, not queued locally' "rc=$rc $(head -3 "$T/err")"; fi
[ ! -s "$T/stub/arm.log" ] && good 'and this machine'"'"'s arm was not handed a far pane'"'"'s line' \
  || bad 'and this machine'"'"'s arm was not handed a far pane'"'"'s line' "$(cat "$T/stub/arm.log")"
grep -q 'stands on faraway' "$T/err" && good 'and the refusal names the machine that owns that queue' \
  || bad 'and the refusal names the machine that owns that queue' "$(head -4 "$T/err")"

# ── 3. the claude shape with an EMPTY box still delivers (the marker is not text) ────
reset; claude_box '❯' >"$T/stub/pane.txt"
rc="$(send w1:p1 'the brief')"
if [ "$rc" = 0 ]; then good 'a claude box holding only its ❯ marker counts as empty'; else bad 'a claude box holding only its ❯ marker counts as empty' "rc=$rc $(head -3 "$T/err")"; fi

# ── 4. the send did not land → it is sent ONCE MORE, and the row says so ─────────────
reset; pi_box '' >"$T/stub/pane.txt"; printf 'idle\n' >"$T/stub/status"
rc="$(send w1:p1 'the brief')"
n="$(grep -c '^prompt' "$T/stub/sent.log")"
if [ "$n" = 2 ]; then good 'an idle worker with a quiet screen is sent to twice'; else bad 'an idle worker with a quiet screen is sent to twice' "sends=$n"; fi
if [ "$rc" = 5 ]; then good 'the door says it never saw working (exit 5)'; else bad 'the door says it never saw working (exit 5)' "rc=$rc"; fi
grep -q '"copy"$' "$T/out" && good 'the row records the resend as a copy' || bad 'the row records the resend as a copy' "$(cat "$T/out")"

# ── 5. `agent get` says idle but the SCREEN shows work → NOT resent (the 2026-11-14 bug)
reset; printf 'idle\n' >"$T/stub/status"
printf '── ⠹ Working ──────%s\n\n%s\n~/p (main)\nmesh: unconfigured\n' "$(printf '─%.0s' $(seq 1 40))" "$R40" >"$T/stub/pane.txt"
rc="$(send w1:p1 'the brief')"
n="$(grep -c '^prompt' "$T/stub/sent.log")"
if [ "$n" = 1 ]; then good 'a spinner on the screen stops the resend (no duplicate brief)'; else bad 'a spinner on the screen stops the resend (no duplicate brief)' "sends=$n"; fi
[ "$rc" = 5 ] && good 'and the door still tells the truth about the status' || bad 'and the door still tells the truth about the status' "rc=$rc"

# ── 5b. the brief was TYPED but never submitted (no spinner, status idle) → Enter, not a copy
# Measured by the helm 2026-11-14: a prompt sent while pi is starting stands in the editor above
# the footer with no spinner, and the status reads idle. Sending the text again would double the
# brief; the door must press Enter instead.
reset; pi_box '' >"$T/stub/pane.txt"; printf 'idle\n' >"$T/stub/status"
pi_box "$(printf '[from agent test-helm (probe)] the brief')" >"$T/stub/pane-typed.txt"
: >"$T/stub/typed-after-prompt"
rc="$(send w1:p1 'the brief')"
if [ "$(grep -c '^prompt' "$T/stub/sent.log")" = 1 ] && [ "$(grep -c '^enter' "$T/stub/sent.log")" = 1 ]; then
  good 'a typed-but-unsent brief is submitted with Enter, not sent a second time'
else bad 'a typed-but-unsent brief is submitted with Enter, not sent a second time' "$(cat "$T/stub/sent.log")"; fi
grep -q '"enter"$' "$T/out" && good 'and the row says Enter was pressed' || bad 'and the row says Enter was pressed' "$(cat "$T/out")"
rm -f "$T/stub/typed-after-prompt" "$T/stub/pane-typed.txt"

# ── 6. no agent in the pane → refused before a single key is pressed ────────────────
reset; : >"$T/stub/noagent"
rc="$(send w1:p1 'the brief')"
if [ "$rc" = 3 ] && [ ! -s "$T/stub/sent.log" ]; then good 'refuses a pane with no agent in it'; else bad 'refuses a pane with no agent in it' "rc=$rc $(head -2 "$T/err")"; fi
rm -f "$T/stub/noagent"

# ── 7. a FAR machine on herdr 0.7.x: agent send, then pane send-keys Enter ──────────
reset; pi_box '' >"$T/stub/pane.txt"
printf 'herdr agent commands:\n  herdr agent list\n  herdr agent send <target> <text>\n  herdr agent get <target>\n' >"$T/stub/help.txt"
rc="$(send faraway:w9:p2 'the brief')"
if grep -q '^send' "$T/stub/sent.log" && grep -q '^enter' "$T/stub/sent.log"; then
  good 'a 0.7.x far side is spoken to with `agent send` then `pane send-keys Enter`'
else bad 'a 0.7.x far side is spoken to with `agent send` then `pane send-keys Enter`' "$(cat "$T/stub/sent.log")"; fi
if grep -q '^prompt' "$T/stub/sent.log"; then bad 'a 0.7.x far side is never handed `agent prompt`'; else good 'a 0.7.x far side is never handed `agent prompt`'; fi
[ "$rc" = 0 ] && good 'the far row reports working' || bad 'the far row reports working' "rc=$rc $(head -2 "$T/err")"
grep -q '"faraway"' "$T/out" && good 'the row names the machine, not an address' || bad 'the row names the machine, not an address' "$(cat "$T/out")"

# ── 8. a FAR machine on herdr 0.9.x: the probe finds `prompt` and uses it ───────────
reset; pi_box '' >"$T/stub/pane.txt"
printf 'Commands:\n  list       List agents\n  prompt     Submit a prompt to an agent\n' >"$T/stub/help.txt"
rc="$(send faraway:w9:p2 'the brief')"
grep -q '^prompt' "$T/stub/sent.log" && good 'a 0.9.x far side is spoken to with `agent prompt`' || bad 'a 0.9.x far side is spoken to with `agent prompt`' "$(cat "$T/stub/sent.log")"
[ "$rc" = 0 ] && good 'the 0.9.x far send lands' || bad 'the 0.9.x far send lands' "rc=$rc $(head -2 "$T/err")"

# ── 9. a machine that is not in the registry is refused BY NAME, never guessed ───────
reset; pi_box '' >"$T/stub/pane.txt"
rc="$(send nosuchplace:w1:p1 'the brief')"
if [ "$rc" = 2 ] && grep -q 'nosuchplace' "$T/err"; then good 'refuses a machine the registry does not name'; else bad 'refuses a machine the registry does not name' "rc=$rc $(head -2 "$T/err")"; fi
if [ ! -s "$T/stub/ssh.log" ]; then good 'and dials nothing at all'; else bad 'and dials nothing at all' "$(cat "$T/stub/ssh.log")"; fi

# ── 10. a plain pane id (one colon) stays LOCAL — no ssh ────────────────────────────
reset; pi_box '' >"$T/stub/pane.txt"
rc="$(send w39:p1V 'the brief')"
if [ ! -s "$T/stub/ssh.log" ] && [ "$rc" = 0 ]; then good 'a pane id with one colon never rides ssh'; else bad 'a pane id with one colon never rides ssh' "rc=$rc ssh=$(cat "$T/stub/ssh.log")"; fi

# ── 11. an ERRAND ID is not a pane: it is resolved to the seat its own record names ──
# Measured 2026-11-20: `eindri-send.sh house-doors-small "…"` answered "no agent stands in
# house-doors-small" (herdr: agent_not_found) while `state/house-doors-small.meta` said
# `seat_pane=w1D:p1` and that pane held the working agent. The record is the address.
reset; pi_box '' >"$T/stub/pane.txt"
mkdir -p "$HOME/state"
printf 'id=an-errand\nwindow=w7:p2\nseat_pane=w7:p2\nbackend=herdr\nharness=pi\n' >"$HOME/state/an-errand.meta"
rc="$(send an-errand 'the brief')"
if [ "$rc" = 0 ]; then good 'an errand id is resolved to its recorded pane and the brief lands'
else bad 'an errand id is resolved to its recorded pane and the brief lands' "rc=$rc $(head -3 "$T/err")"; fi
grep -q '"an-errand","this machine","w7:p2"' "$T/out" \
  && good 'the row names the resolved pane, so the record and the send agree' \
  || bad 'the row names the resolved pane, so the record and the send agree' "$(cat "$T/out")"
grep -q 'is an errand, not a pane' "$T/err" && good 'the resolution is SAID, not silent' || bad 'the resolution is SAID, not silent' "$(head -3 "$T/err")"

# an errand whose record names a pane with no agent is refused, and named
reset; : >"$T/stub/noagent"
printf 'id=dead-errand\nseat_pane=w7:p9\n' >"$HOME/state/dead-errand.meta"
rc="$(send dead-errand 'the brief')"
if [ "$rc" = 3 ] && [ ! -s "$T/stub/sent.log" ]; then good 'an errand whose recorded seat is empty is refused, and nothing is typed'
else bad 'an errand whose recorded seat is empty is refused, and nothing is typed' "rc=$rc $(head -2 "$T/err")"; fi
rm -f "$T/stub/noagent"

# ── 12. --resolve answers "which pane does this mean?" with no herdr and no send ─────
reset
env PATH="$T/bin:$PATH" YMIR_FLEET_REGISTRY="$HOME/hodd/data/fleet.json" \
    bash "$DOOR" --resolve an-errand >"$T/out" 2>"$T/err"
grep -q '"an-errand","w7:p2","state/an-errand.meta"' "$T/out" \
  && good '--resolve names the pane and the record it came from' \
  || bad '--resolve names the pane and the record it came from' "$(cat "$T/out")"
[ ! -s "$T/stub/sent.log" ] && good '--resolve types nothing' || bad '--resolve types nothing' "$(cat "$T/stub/sent.log")"
env PATH="$T/bin:$PATH" YMIR_FLEET_REGISTRY="$HOME/hodd/data/fleet.json" \
    bash "$DOOR" --resolve w1:p1 >"$T/out" 2>&1
grep -q '"w1:p1","w1:p1","no errand record' "$T/out" \
  && good 'a real pane id resolves to itself' \
  || bad 'a real pane id resolves to itself' "$(cat "$T/out")"

printf '\neindri-send: %s ok, %s failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
