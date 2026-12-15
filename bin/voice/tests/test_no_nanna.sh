#!/usr/bin/env bash
# test_no_nanna.sh — Rödd's voice is Vár (the Allfather, 2026-12-15: "Nanna should have changed name").
# No string a person or an agent reads from the voice side may say Nanna: the voice scripts, the seat render, the
# contract, the naming table, the skill docs. Exempt: a line marked `legacy-id` (it recognises old room lines or
# saved data), a CHANGE LOG line (`Prior text:`), the history under docs/, and lower-case identifiers (nanna_memory).
set -u
cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
pass=0; fail=0
files=$(git ls-files 'bin/voice' 'bin/seat/seat-surface.sh' 'bin/records/nanna_memory.py' 'bin/records/nanna-memory.sh' \
  'AGENTS.md' '.agents/assets/agents/naming.md' '.agents/skills/galdr-ymirsystem/assets' 'apps/README.md' \
  | grep -vE 'tests/(test_rodd_wake|test_voice_confirm_hearback)|test_no_nanna|\.(wav|png|onnx)$')
hits=""
for f in $files; do
  [ -f "$f" ] || continue
  h=$(grep -nI 'Nanna' "$f" | grep -v 'legacy-id' | grep -v 'Prior text:' | sed "s|^|$f:|")
  [ -n "$h" ] && hits="$hits$h"$'\n'
done
if [ -z "$hits" ]; then echo "ok   no shown string on the voice side says Nanna"; pass=1
else echo "FAIL a shown string says Nanna — it is Vár:"; printf '%s' "$hits"; fail=1; fi
# the room line the helm and the arm write is Vár's
grep -q 'room_append "\$STATE_ROOT" "Vár"' bin/voice/rodd-arm.sh && echo "ok   the arm writes Vár's room lines" || { echo "FAIL the arm does not write Vár's room lines"; fail=1; }
echo "$pass passed, $fail failed"; exit $fail
