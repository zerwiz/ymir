#!/usr/bin/env bash
# test_veil_reaches_the_arm.sh — a Veil id reaches the arm holder on a road it reads (2026-12-13).
# On the heart the pi arm answered none of 280 reports: the id rode no wake when the handoff failsafe delivered
# first, every pane resend found "no live pane for the lock owner", and a collapsed REPORTS row hid the ids that
# did ride. Each road is proved here with fakes; nothing real is told, and GitHub is a fake `gh`.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
pass=0; fail=0
ok()  { printf '  PASS %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/doors"
for d in arm reply; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/%s.log"\n[ -e "%s/%s.refuse" ] && exit 3\nexit 0\n' "$T" "$d" "$T" "$d" >"$T/doors/$d"
done
# the pane door as the heart measured it: exit 0, and the injection did not happen
cat >"$T/doors/pane" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$T/pane.log"
echo "eindri-notify: no live pane for the lock owner (pid 4038986) — the line is in the wake queue and the helm drains it at the next turn; the chat injection did not happen." >&2
exit 0
EOF
# GitHub: PR 1 is MERGED, PR 2 is CLOSED, PR 3 is OPEN
cat >"$T/doors/gh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$T/gh.log"
case "\$*" in
  *pull/1\ *) echo MERGED ;; *pull/2\ *) echo CLOSED ;; *pull/3\ *) echo OPEN ;; *) exit 1 ;;
esac
EOF
chmod +x "$T/doors/"*
V="$root/bin/agents/veil.sh"
echo "test_veil_reaches_the_arm"

# 1 · the acclaim: an errand the handoff failsafe already delivered still hands its id to the arm
st="$T/state"; mkdir -p "$st/eindri-handoff"
printf 'mode=local-only\n' >"$st/r1.meta"
printf 'handed off\n' >"$st/eindri-handoff/r1.report"
env "BROKK_STATE_OVERRIDE=$st" YMIR_AUTO_REVIEW=off YMIR_NO_INJECT=1 VEIL_PR_CHECKS=off "YMIR_ACCLAIM_WELL=$T/no-well" \
  "VEIL_TELL_DOOR=$T/doors/arm" "VEIL_PANE_DOOR=$T/doors/pane" "VEIL_REPLY_DOOR=$T/doors/reply" \
  bash "$root/bin/agents/eindri-acclaim.sh" r1 --terminal done --evidence "echo 1 passed" --line "reviewed it" >/dev/null 2>&1
vid="$(sed -n 's/.*"id": "\(veil-[^"]*\)", "event": "sent".*/\1/p' "$st/veil/ledger.jsonl" 2>/dev/null | head -1)"
[ -n "$vid" ] && ok "the acclaim records a Veil id ($vid)" || bad "no id: $(cat "$st/veil/ledger.jsonl" 2>/dev/null)"
grep -q "veil.sh received $vid" "$T/arm.log" 2>/dev/null \
  && ok "an errand delivered first by another road hands its id to the arm's queue" \
  || bad "the id rode no line the arm reads: arm.log=$(cat "$T/arm.log" 2>/dev/null) wake=$(cat "$st/.wake-queue" 2>/dev/null)"
grep -q '"road": "queued-by-caller"' "$st/veil/ledger.jsonl" && bad "the ledger claims a queued wake nobody wrote" \
  || ok "the ledger does not claim the caller queued it"

# 2 · the sweep: a pane resend that did not happen goes into the arm's own queue
export VEIL_STATE="$T/veil" VEIL_TELL_DOOR="$T/doors/arm" VEIL_PANE_DOOR="$T/doors/pane" VEIL_REPLY_DOOR="$T/doors/reply" LANDING_GH="$T/doors/gh"
out="$("$V" send --queued --from "agent w1" "built the door" 2>&1)"
id="$(printf '%s\n' "$out" | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
: >"$T/arm.log"
VEIL_RECEIPT_S=0 VEIL_RED_S=99999 "$V" sweep >/dev/null 2>&1
grep -q "$id" "$T/pane.log" && ok "the sweep tries the holder's pane first" || bad "pane: $(cat "$T/pane.log" 2>/dev/null)"
grep -q "\[veil $id\].*veil.sh received $id" "$T/arm.log" 2>/dev/null \
  && ok "the pane did not take it, so the arm's queue carries the id and the answer" || bad "arm: $(cat "$T/arm.log" 2>/dev/null)"
"$V" status "$id" | grep -q '"UNRECEIVED","report","agent w1",[0-9]*,"yes"' && ok "the arm resend is recorded as a resend" \
  || bad "status: $("$V" status "$id")"
: >"$T/arm.log"
VEIL_RECEIPT_S=0 VEIL_RED_S=99999 "$V" sweep >/dev/null 2>&1
grep -q "$id" "$T/arm.log" && bad "the arm was told twice" || ok "the arm is told once, not every sweep"

# 3 · SETTLED: a report about a merged or closed PR asks nothing of the holder; an open one stays owed
o1="$("$V" send --queued --from "agent pr-acme--widget-1-review" "APPROVE on PR #1" 2>&1 | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
o2="$("$V" send --queued --from "agent rework-x" "fixed https://github.com/acme/widget/pull/2 as asked" 2>&1 | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
o3="$("$V" send --queued --from "agent pr-acme--widget-3-review" "NEEDS-REWORK on PR #3" 2>&1 | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
o4="$("$V" send --queued --from "agent rework-y" "NEEDS-REWORK on PR #1 (no repository named)" 2>&1 | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
VEIL_RECEIPT_S=0 VEIL_RED_S=99999 "$V" sweep >/dev/null 2>&1
"$V" status "$o1" | grep -q '"SETTLED"' && ok "a review of a MERGED PR is SETTLED" || bad "o1: $("$V" status "$o1")"
"$V" status "$o2" | grep -q '"SETTLED"' && ok "a report naming a CLOSED PR's URL is SETTLED" || bad "o2: $("$V" status "$o2")"
"$V" status "$o3" | grep -q '"UNRECEIVED"' && ok "a report on an OPEN PR stays owed" || bad "o3: $("$V" status "$o3")"
"$V" status "$o4" | grep -q '"UNRECEIVED"' && ok "a bare 'PR #n' is never guessed" || bad "o4: $("$V" status "$o4")"
grep "\"$o1\"" "$VEIL_STATE/ledger.jsonl" | grep -q '"event": "settled".*acme/widget/pull/1 is MERGED' \
  && ok "the settled event records the PR and its state as the reason" || bad "reason: $(grep "$o1" "$VEIL_STATE/ledger.jsonl")"
grep "\"$o1\"" "$VEIL_STATE/ledger.jsonl" | grep -q '"event": "received"' && bad "settling wrote a fake RECEIVED" \
  || ok "settling is not a RECEIVED"
pend="$("$V" pending)"
printf '%s' "$pend" | grep -q "$o1" && bad "a settled item is still pending" || ok "a settled item leaves the pending list"
printf '%s' "$pend" | grep -q "$o3" && ok "the open one is still pending" || bad "o3 not pending"
n="$(grep -c 'pull/3 ' "$T/gh.log")"
VEIL_RECEIPT_S=0 VEIL_RED_S=99999 "$V" sweep >/dev/null 2>&1
[ "$(grep -c 'pull/3 ' "$T/gh.log")" = "$n" ] && ok "an open PR is not asked again inside VEIL_SETTLE_EVERY_S" || bad "asked again"
out="$(cd "$T" && TROUBLE_HOST=t TROUBLE_VEIL_LEDGER="$VEIL_STATE/ledger.jsonl" TROUBLE_RECEIPT_S=0 \
  python3 "$root/bin/ward/trouble.py" "$root" "$T/home" "$T/state" read --only receipts 2>&1)"
if printf '%s' "$out" | grep -q 'widget-3-review' && ! printf '%s' "$out" | grep -q "widget-1-review\|rework-x"; then
  ok "the trouble panel counts the open report and not the settled ones"
else bad "panel: $out"; fi
"$V" received "$o1" --by helm >/dev/null 2>&1 && "$V" status "$o1" | grep -q '"RECEIVED"' \
  && ok "a settled item can still be received by hand" || bad "late receipt"

# 3b · a CLOSED, unmerged PR is not a settlement when work still owes a landing (judge of #1138, DATA-LOSS):
# the old sweep settled it and the report never reached cmd_answer, where owed_row writes the landing duty.
mkdir -p "$T/eindri-reports" $T/closed-repo
# a real repository dir with a GitHub remote, so that asking owed_row would reach `gh pr list --head` too
if git init -q "$T/closed-repo" 2>/dev/null; then git -C "$T/closed-repo" remote add origin git@github.com:acme/widget.git; fi
cat >"$T/eindri-reports/closed-work.md" <<EOF
# closed-work

## Record

- commit: 1234567
- branch: eindri/closed-work
- repo: $T/closed-repo
- machine: t
- where: local only
EOF
c1="$("$V" send --queued --from "agent closed-work" "shipped https://github.com/acme/widget/pull/2 — the branch was closed unmerged" 2>&1 | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
printf 'kind=scout\n' >"$T/pr-acme--widget-2-review.meta"
c2="$("$V" send --queued --from "agent pr-acme--widget-2-review" "NEEDS-REWORK on PR #2" 2>&1 | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
VEIL_RECEIPT_S=0 VEIL_RED_S=99999 "$V" sweep >/dev/null 2>&1
"$V" status "$c1" | grep -q '"UNRECEIVED"' \
  && ok "a CLOSED PR with an unlanded branch leaves the report UNRECEIVED, not SETTLED" \
  || bad "a closed, unlanded report was settled: $("$V" status "$c1")"
"$V" pending | grep -q "$c1" && ok "the closed, unlanded report still waits for a receipt" || bad "c1 left pending"
"$V" status "$c2" | grep -q '"SETTLED"' && ok "a review (scout) errand on a CLOSED PR still settles" \
  || bad "c2: $("$V" status "$c2")"
grep "\"$c1\"" "$VEIL_STATE/ledger.jsonl" | grep -q '"event": "settled"' \
  && bad "a settled event was written for work a CLOSED PR does not land" \
  || ok "no settled event is written for a closed, unlanded report"
# the duty of a closed, unlanded report is kept with the state: a second sweep inside the window asks GitHub nothing
asked_n="$(grep -c 'pull/2\|pr list' "$T/gh.log")"
[ "$asked_n" -gt 0 ] && ok "the first sweep does ask GitHub about the closed, unlanded report ($asked_n line(s))" \
  || bad "the first sweep asked GitHub nothing, so the check below proves nothing"
VEIL_RECEIPT_S=0 VEIL_RED_S=99999 "$V" sweep >/dev/null 2>&1
[ "$(grep -c 'pull/2\|pr list' "$T/gh.log")" = "$asked_n" ] \
  && ok "a closed, unlanded report asks GitHub nothing again inside VEIL_SETTLE_EVERY_S" \
  || bad "the sweep asked GitHub again: $(grep 'pull/2\|pr list' "$T/gh.log" | tail -3)"
"$V" status "$c1" | grep -q '"UNRECEIVED"' && ok "the closed, unlanded report is still owed after the second sweep" \
  || bad "c1 after the second sweep: $("$V" status "$c1")"

# 4 · the drain: collapsed errand reports still name the ids the holder must answer
TREE="$T/tree"; S="$T/dstate"; M="$T/machine"
mkdir -p "$TREE/bin" "$S" "$M"
cp -R "$root/bin/time" "$root/bin/vault" "$root/bin/records" "$root/bin/fleet" "$TREE/bin/"
rm -f "$TREE/bin/records/open-work.sh"
ln -s "$root/src" "$TREE/src"
{ printf '1700000000\t1\tsignal\ta\teindri pr-acme--widget-1-review reported: APPROVE [veil veil-1700000000-aaaa — answer: bin/agents/veil.sh received veil-1700000000-aaaa]\tclass=report\n'
  printf '1700000001\t2\tsignal\tb\teindri pr-acme--widget-3-review reported: NEEDS-REWORK [veil veil-1700000001-bbbb — answer: bin/agents/veil.sh received veil-1700000001-bbbb]\tclass=report\n'
} >"$S/.wake-queue"
out="$(env -i PATH="$PATH" HOME="$T" XDG_STATE_HOME="$T/xdg" YMIR_HOME="$T/home" BROKK_STATE_OVERRIDE="$S" \
  BROKK_MACHINE_STATE_DIR="$M" bash "$TREE/bin/time/saga-wake-drain.sh" drain 2>&1)"
row="$(printf '%s\n' "$out" | grep '^REPORTS ')"
[ -n "$row" ] && ok "two errand reports collapse to one REPORTS row" || bad "no collapsed row: $out"
printf '%s' "$row" | grep -q 'veil-1700000000-aaaa' && printf '%s' "$row" | grep -q 'veil-1700000001-bbbb' \
  && printf '%s' "$row" | grep -q 'veil.sh received' \
  && ok "the collapsed row names every Veil id and how to answer it" || bad "row hides the ids: $row"

echo "test_veil_reaches_the_arm: $pass passed, $fail failed"
[ "$fail" = 0 ]
