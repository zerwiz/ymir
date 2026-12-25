#!/usr/bin/env bash
# test_herdr_names.sh — the one naming grammar for Ymir's herdr panes and agents (plan 460).
#
#   1. the grammar: arm:<seat> · eindri:<errand> · review:<target> · nornir:<job> · shell
#   2. parsing: the id and the kind inside a name; a legacy name is its own id
#   3. set: the pane label AND the agent name get the same name, and one missing verb is not fatal
#   4. arm-seat: the arm's name comes from the seat file, never invented
#   5. readers: roster and who find an errand by its bare id when herdr holds eindri:<id>
#   6. wards: the launchers name their panes through the grammar, never by the old spellings
#
# Fake herdr only; no real pane is touched.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
N="$ROOT/bin/seat/herdr-names.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n     %s\n' "$1" "${2:-}"; }
eq()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "want '$3', got '$2'"; fi; }

# ── 1. the grammar ───────────────────────────────────────────────────────────
eq "arm holder"                 "$(bash "$N" make arm forseti)"              "arm:forseti"
eq "eindri worker"              "$(bash "$N" make eindri audit-459-fixes)"   "eindri:audit-459-fixes"
eq "reviewer on a PR"           "$(bash "$N" make review pr-1310)"           "review:pr-1310"
eq "nornir job"                 "$(bash "$N" make nornir groa-update)"       "nornir:groa-update"
eq "plain shell"                "$(bash "$N" make shell)"                    "shell"
eq "a name is never wrapped twice" "$(bash "$N" make eindri eindri:x)"       "eindri:x"
eq "spaces and colons are made safe" "$(bash "$N" make review 'pr 1310:a')"  "review:pr-1310-a"
bash "$N" make wizard x >/dev/null 2>&1; eq "a kind outside the grammar is refused" "$?" "2"
bash "$N" make eindri "" >/dev/null 2>&1; eq "a kind with no id is refused" "$?" "2"

# ── 2. parsing ───────────────────────────────────────────────────────────────
eq "id of an eindri name"       "$(bash "$N" id eindri:audit-459)"   "audit-459"
eq "id of a legacy name"        "$(bash "$N" id reviewer)"           "reviewer"
eq "kind of a nornir name"      "$(bash "$N" kind nornir:groa-update)" "nornir"
eq "kind of the shell"          "$(bash "$N" kind shell)"            "shell"
eq "kind of a terminal title"   "$(bash "$N" kind 'π - 2ca983f45b81')" "legacy"
bash "$N" check arm:forseti; eq "arm:forseti follows the grammar" "$?" "0"
bash "$N" check nornir-update; eq "nornir-update does not" "$?" "1"
bash "$N" check None; eq "None does not" "$?" "1"
bash "$N" check 'eindri:'; eq "a bare kind does not" "$?" "1"

# ── 3. set ───────────────────────────────────────────────────────────────────
mkdir -p "$T/bin"
cat >"$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
[ "$1 $2" = "pane rename" ] && [ -n "${NO_PANE_RENAME:-}" ] && exit 1
exit 0
S
chmod +x "$T/bin/herdr"; export CALLS="$T/calls"
PATH="$T/bin:$PATH" bash "$N" set w1:p1 arm:forseti; eq "set: succeeds" "$?" "0"
grep -qx "pane rename w1:p1 arm:forseti" "$CALLS" && ok "set: the pane label is named" || bad "set: the pane label is named" "$(cat "$CALLS")"
grep -qx "agent rename w1:p1 arm:forseti" "$CALLS" && ok "set: the agent is named the same" || bad "set: the agent is named the same" "$(cat "$CALLS")"
: >"$CALLS"; NO_PANE_RENAME=1 PATH="$T/bin:$PATH" bash "$N" set w1:p1 arm:forseti
eq "set: a herdr without pane rename still names the agent" "$?" "0"

# ── 4. arm-seat ──────────────────────────────────────────────────────────────
printf 'host=box\nprimary=forseti\nrole=ledger\n' >"$T/seat"
eq "arm-seat: from the seat file" "$(YMIR_SEAT_FILE="$T/seat" bash "$N" arm-seat)" "arm:forseti"
YMIR_SEAT_FILE="$T/none" bash "$N" arm-seat >/dev/null 2>&1; eq "arm-seat: an unnamed seat invents no name" "$?" "1"
out="$(PATH="$T/bin:$PATH" HOME="$T/home" YMIR_SEAT_FILE="$T/none" bash "$ROOT/bin/seat/arm-seat.sh" status 2>&1 || true)"
case "$out" in *'"arm:unnamed"'*) ok "arm-seat: an unnamed seat's arm name stays arm:unnamed" ;;
  *) bad "arm-seat: an unnamed seat's arm name stays arm:unnamed" "$out" ;; esac

# ── 5. readers ───────────────────────────────────────────────────────────────
cat >"$T/agents.json" <<'J'
{"result":{"agents":[{"pane_id":"w1:p1","name":"eindri:audit-459","agent":"claude","cwd":"/nowhere","agent_status":"working"},
                     {"pane_id":"w1:p2","name":"arm:forseti","agent":"pi","cwd":"/nowhere","agent_status":"idle"}]}}
J
out="$(ROSTER_HERDR_FIXTURE="$T/agents.json" ROSTER_PS_FIXTURE=/dev/null ROSTER_STATE_FILE="$T/roster.json" bash "$ROOT/bin/seat/roster.sh" 2>/dev/null)"
case "$out" in *"eindri:audit-459"*audit-459*) ok "roster: the errand is the id inside eindri:<id>" ;;
  *) bad "roster: the errand is the id inside eindri:<id>" "$out" ;; esac
cat >"$T/bin/herdr" <<S
#!/usr/bin/env bash
case "\$1 \$2" in
  "agent list") cat "$T/agents.json" ;;
  "pane current") echo '{"result":{"pane":{"pane_id":"w9:p9"}}}' ;;
  *) echo '{}' ;;
esac
S
out="$(PATH="$T/bin:$PATH" bash "$ROOT/bin/seat/who.sh" audit-459 2>&1)"
case "$out" in *'"eindri:audit-459","w1:p1"'*) ok "who: a bare errand id finds eindri:<id>" ;;
  *) bad "who: a bare errand id finds eindri:<id>" "$out" ;; esac

# ── 6. wards on the launchers ────────────────────────────────────────────────
grep -q 'herdr-names.sh' "$ROOT/bin/seat/herdr-run.sh"        && ok "herdr-run names through the grammar" || bad "herdr-run names through the grammar"
grep -q 'herdr-names.sh' "$ROOT/bin/pi/pi-seat.sh"            && ok "pi-seat names through the grammar"   || bad "pi-seat names through the grammar"
grep -q 'herdr-names.sh' "$ROOT/bin/seat/arm-seat.sh"         && ok "arm-seat names through the grammar"  || bad "arm-seat names through the grammar"
grep -q 'herdr-names.sh' "$ROOT/bin/forge/review-seat.sh"     && ok "review-seat names through the grammar" || bad "review-seat names through the grammar"
grep -q 'herdr-names.sh' "$ROOT/bin/time/nornir-job-groa-update.sh" && ok "the groa job names through the grammar" || bad "the groa job names through the grammar"
! grep -q -- '--label "pi:\$NAME"' "$ROOT/bin/pi/pi-seat.sh"  && ok "pi-seat no longer labels pi:<name>"   || bad "pi-seat no longer labels pi:<name>"
! grep -q 'seat_name="nornir-update"' "$ROOT/bin/time/nornir-job-groa-update.sh" && ok "the groa job no longer names nornir-update" || bad "the groa job no longer names nornir-update"
! grep -qE 'agent start reviewer ' "$ROOT/bin/forge/review-seat.sh" && ok "review-seat no longer starts a bare 'reviewer'" || bad "review-seat no longer starts a bare 'reviewer'"
! grep -qE 'hdr agent (rename "\$pane"|prompt) "\$NAME"' "$ROOT/bin/seat/herdr-run.sh" && ok "herdr-run never names or prompts by the bare errand id" || bad "herdr-run never names or prompts by the bare errand id"

printf '\ntest_herdr_names: %s ok, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
