#!/usr/bin/env bash
# test_pending_detail.sh — pending.sh --json carries what a window needs to ANSWER an item (plan 406 §3.8):
# a decision's id, question and recommendation, and a wake's line number and whole text. Runs on a fixture home;
# gh is a stub, so nothing leaves the machine.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL %s — %s\n' "$1" "$2"; }

mkdir -p "$T/home/state" "$T/bin"
printf '#!/bin/sh\necho "[]"\n' > "$T/bin/gh"; chmod +x "$T/bin/gh"
export YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" PATH="$T/bin:$PATH"

YMIR_STATE_DIR="$T/home/state" bash "$ROOT/bin/agents/decision.sh" ask "Which colour is the door?" \
  --recommend "bronze" --why "the cloth says so" --kind product --change-if "he names another" >/dev/null 2>&1
printf 'first wake line\n\nthird line, the second was blank\n' > "$T/home/state/.wake-queue"

out="$(bash "$ROOT/bin/seat/pending.sh" --json 2>/dev/null)"
printf '%s' "$out" | python3 -c '
import json, sys
d = json.load(sys.stdin)
dec = [i for i in d["items"] if i["kind"] == "decision" and i.get("id", "").startswith("D-")]
assert dec, "no decision item carries an id"
x = dec[0]
assert x["question"] == "Which colour is the door?", x
assert x["recommend"] == "bronze", x
assert x["why"] == "the cloth says so", x
assert x["decision_kind"] == "product", x
' && ok "a decision item carries id, question, recommendation, why and kind" || bad "decision detail" "$out"

printf '%s' "$out" | python3 -c '
import json, sys
d = json.load(sys.stdin)
w = [i for i in d["items"] if i["kind"] == "wake"]
assert [i["line"] for i in w] == [1, 3], w
assert w[1]["text"] == "third line, the second was blank", w
assert all(set(("kind", "what", "where", "since")) <= set(i) for i in d["items"]), "an old field went missing"
' && ok "a wake item carries its line number and whole text; the old four fields stay" || bad "wake detail" "$out"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
