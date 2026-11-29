#!/usr/bin/env bash
# test_decision.sh — a decision is asked once (plan 388). A scratch state; no real worker, pane or arm is told.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
D="$ROOT/bin/agents/decision.sh"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
has()  { if grep -qF -- "$2" <<<"$3"; then good "$1"; else bad "$1" "$3"; fi; }
rc_is() { if [ "$2" = "$3" ]; then good "$1"; else bad "$1" "exit $3, wanted $2"; fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_STATE_DIR="$T/state" DECISION_STATE="$T/state" PYTHONDONTWRITEBYTECODE=1 YMIR_HOME="$T/home"
mkdir -p "$T/state" "$T/home"
cat >"$T/answer.sh" <<S
#!/usr/bin/env bash
case "\$1" in silent) exit 3 ;; esac
printf 'answer %s | %s\n' "\$1" "\$2" >>"$T/told"
S
cat >"$T/tell.sh" <<S
#!/usr/bin/env bash
printf 'tell %s\n' "\$*" >>"$T/told"; exit \${TELL_RC:-0}
S
export DECISION_ANSWER_DOOR="$T/answer.sh" DECISION_TELL_DOOR="$T/tell.sh"; : >"$T/told"
Q="Which default port should the hall use?"

o="$(bash "$D" check "$Q")"; rc_is "an unasked question is not in the ledger" 1 $?
o="$(bash "$D" ask "$Q" 2>&1)"; rc_is "a question with no recommendation is refused" 2 $?
o="$(bash "$D" ask "$Q" --recommend 4000 --why "it is free" --kind product 2>&1)"; rc_is "a product value needs its change-if line" 2 $?
o="$(bash "$D" ask "$Q" --recommend 4000 --why "it is free" --blocks first)"; rc_is "a new decision is recorded" 4 $?
has "a judgement value is not the agent's to choose" "do not choose it" "$o"
[ -s "$T/state/D-0001.decision" ] && good "it sits in Urd's store, where the head counts it" || bad "store" "$(ls -R "$T/state")"
o="$(bash "$D" ask "which default port should the hall use" --blocks silent)"; rc_is "the second worker is pointed at it" 3 $?
has "with its id" "D-0001 open" "$o"
bash "$D" ask "Which default port should the hall use for pull request 13?" --recommend x --why y >/dev/null; rc_is "another number is another decision" 4 $?
bash "$D" ask "Should the hall keep its logs?" --recommend yes --why audit --kind product --change-if "the disk fills" >/dev/null
o="$(bash "$D" check "Should the hall keep its logs?")"; has "a product value lets the work go on" "go on with the recommendation" "$o"
o="$(bash "$D" head 2)"; has "the head leads with the one blocking most, and its recommendation" "D-0001 Which default port should the hall use? → recommended: 4000 · blocks 2" "$(head -1 <<<"$o")"
has "and says how many are left" "1 more" "$o"

o="$(bash "$D" answer D-0001 "use 4100" 2>&1)"; rc_is "an answer without the operator's word is refused" 2 $?
o="$(TELL_RC=1 bash "$D" answer D-0001 "use 4100" --word "terminal, today" 2>&1)"; rc_is "an unreached errand is reported" 1 $?
has "the errand with a question is answered through its door" "answer first | Decision D-0001 is answered: use 4100" "$(cat "$T/told")"
has "the errand without one is told by fleet-tell" "tell --to silent" "$(cat "$T/told")"
: >"$T/told"; bash "$D" tell D-0001 >/dev/null; rc_is "tell again reaches the one left" 0 $?
[ "$(grep -c . "$T/told")" = 1 ] && good "and only that one" || bad "only that one" "$(cat "$T/told")"
[ -f "$T/state/decisions/D-0001.decision" ] && [ ! -e "$T/state/D-0001.decision" ] && good "an answered entry is kept, and leaves the open count" || bad "kept"
o="$(bash "$D" ask "$Q" --blocks late)"; rc_is "an answered question is answered at once" 0 $?
has "with the answer to cite" "use 4100" "$o"
bash "$D" answer D-0001 "use 5000" --word again >/dev/null 2>&1; rc_is "an answer is never overwritten" 1 $?
o="$(bash "$D" list --all)"; has "ids are never reused" '"D-0003"' "$o"

# the ask road: reply.sh --ask points at the ledger instead of filing
export YMIR_REPLY_STATE="$T/replies"; mkdir -p "$T/replies/errands"
printf 'origin=agent helm · arm here · here\nshelf=%s\n' "$T/state" >"$T/replies/errands/w2"
o="$(YMIR_REPLY_ARM="$T/tell.sh" bash "$ROOT/bin/agents/reply.sh" --ask --errand w2 "$Q" 2>&1)"; rc_is "reply --ask on a recorded question succeeds" 0 $?
has "it answers from the ledger" "use 4100" "$o"
[ ! -e "$T/state/eindri-questions/w2.md" ] && good "no second question is filed" || bad "filed" "$(cat "$T/state/eindri-questions/w2.md")"
: >"$T/told"
o="$(YMIR_REPLY_ARM="$T/tell.sh" bash "$ROOT/bin/agents/reply.sh" --ask --errand w2 "May I rename the wake queue?" 2>&1)"
[ -s "$T/state/eindri-questions/w2.md" ] && good "a question the ledger does not hold is filed as before" || bad "unfiled" "$o"
rm "$T/state/eindri-questions/w2.md"
YMIR_REPLY_ARM="$T/tell.sh" bash "$ROOT/bin/agents/reply.sh" --ask --new --errand w2 "$Q" >/dev/null 2>&1
[ -s "$T/state/eindri-questions/w2.md" ] && good "--new asks it all the same" || bad "--new"
rm "$T/state/eindri-questions/w2.md"
YMIR_REPLY_DECISION=/nonexistent YMIR_REPLY_ARM="$T/tell.sh" bash "$ROOT/bin/agents/reply.sh" --ask --errand w2 "$Q" >/dev/null 2>&1
[ -s "$T/state/eindri-questions/w2.md" ] && good "a ledger that cannot be read never swallows a question" || bad "swallowed"

# seeding groups the same question and writes nothing
mkdir -p "$T/q"; echo "# May I delete the old cache?" >"$T/q/a.md"; echo "may I delete the old cache" >"$T/q/b.md"; echo "Ship it today?" >"$T/q/c.md"
before="$(ls "$T/state" | sort)"; o="$(bash "$D" seed --dir "$T/q")"
has "three filed questions are two distinct" "3,2" "$o"
[ "$before" = "$(ls "$T/state" | sort)" ] && good "seed writes nothing" || bad "seed wrote"

printf '\ndecision ledger: %s ok, %s failed\n' "$ok" "$fail"; [ "$fail" = 0 ]
