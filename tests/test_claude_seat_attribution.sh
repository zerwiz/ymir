#!/usr/bin/env bash
# test_claude_seat_attribution.sh — plan 441 (P-0165/P-0181): every Claude seat carries one verified profile:
# dontAsk, Bash allowed (so commits do not wait at a permission prompt), AI attribution off.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d /tmp/claude-attr.XXXXXX)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf '  ok   %s\n' "$1"; }; bad() { printf '  FAIL %s %s\n' "$1" "${2:-}"; fail=1; }
W="$ROOT/.agents/harnesses/claude-worker.settings.json"; J="$ROOT/.agents/harnesses/claude-judge.settings.json"
python3 - "$W" "$J" <<'PY' && ok "both profiles switch AI attribution off" || bad "profiles"
import json, sys
for p in sys.argv[1:]:
    d = json.load(open(p))
    assert d.get("includeCoAuthoredBy") is False, p
    a = d.get("attribution")
    assert isinstance(a, dict) and a.get("commit") == "" and a.get("pr") == "", p
PY
bash "$ROOT/bin/seat/claude-seat.sh" settings "$T" "$T/settings.json" sindri >/dev/null 2>&1
python3 "$ROOT/src/ymir_runtime/claude_seat.py" verify "$T/settings.json" >/dev/null 2>&1 \
  && ok "a rendered worker settings file passes verification" || bad "verify refused the rendered settings"
bash "$ROOT/bin/seat/claude-seat.sh" verify "$T/settings.json" >/dev/null 2>&1 \
  && ok "claude-seat.sh verify passes the rendered settings" || bad "claude-seat verify"
cp "$T/settings.json" "$T/bad.json"
python3 - "$T/bad.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); d["permissions"]["defaultMode"] = "acceptEdits"; json.dump(d, open(p, "w"))
PY
python3 "$ROOT/src/ymir_runtime/claude_seat.py" verify "$T/bad.json" >/dev/null 2>&1 \
  && bad "verify accepted acceptEdits" || ok "verify refuses a seat that lost dontAsk"
cp "$T/settings.json" "$T/bad.json"
python3 - "$T/bad.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); d["permissions"]["allow"] = [r for r in d["permissions"]["allow"] if r != "Bash"]; json.dump(d, open(p, "w"))
PY
python3 "$ROOT/src/ymir_runtime/claude_seat.py" verify "$T/bad.json" >/dev/null 2>&1 \
  && bad "verify accepted a seat with no Bash" || ok "verify refuses a seat whose commit would prompt"
cp "$T/settings.json" "$T/bad.json"
python3 - "$T/bad.json" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); d["includeCoAuthoredBy"] = True; json.dump(d, open(p, "w"))
PY
python3 "$ROOT/src/ymir_runtime/claude_seat.py" verify "$T/bad.json" >/dev/null 2>&1 \
  && bad "verify accepted attribution on" || ok "verify refuses AI attribution left on"
out="$(bash "$ROOT/bin/seat/claude-seat.sh" args "$T" sonnet "$T/args.json" sindri 2>/dev/null | tr '\n' ' ')"
case "$out" in *"--permission-mode dontAsk --settings"*) ok "claude-seat args launches in dontAsk with its settings" ;; *) bad "claude-seat args: $out" ;; esac
grep -q 'claude-attribution' "$ROOT/bin/seat/harness-extensions-install.sh" && grep -q 'includeCoAuthoredBy' "$ROOT/bin/seat/harness-extensions-install.sh" \
  && ok "the Claude seat render turns attribution off for every repository" || bad "seat render lacks attribution off"
grep -q 'claude_seat.py" verify' "$ROOT/bin/seat/herdr-run.sh" && grep -q 'claude_seat.py" verify' "$ROOT/bin/agents/einherjar-spawn.sh" \
  && ok "both Claude seat roads verify the settings before seating" || bad "a Claude road lacks the verify guard"
[ "$fail" = 0 ] && echo "test_claude_seat_attribution: PASS" || echo "test_claude_seat_attribution: FAIL"
exit "$fail"
