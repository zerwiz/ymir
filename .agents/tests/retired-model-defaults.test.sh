#!/usr/bin/env bash
# No shipped default may ask a rail for a retired model (Qwen3.6, retired 2026-12-15).
# Comments that record what once happened are history and stay; code that asks does not.
set -u
cd "$(dirname "$0")/../.." || exit 1
hits="$(git grep -n -i 'qwen3\.6-35b' -- bin/fleet/work.py bin/ward/garmr-bite.sh bin/ward/garmr/escalate.py \
  .agents/config/garmr-rules.example.yaml .agents/config/guardian.yaml.example .agents/config/logretta-stack.example.yaml \
  systems/snotra/services/ear/snotra-talk.py systems/skirnir/services/room-squad.sh tools/mill/worker.sh)"
if [ -n "$hits" ]; then printf 'FAIL: a shipped default still names a retired model:\n%s\n' "$hits"; exit 1; fi
bash -n tools/mill/worker.sh || { echo "FAIL: tools/mill/worker.sh does not parse"; exit 1; }
grep -q "sys.argv\[2\]" tools/mill/worker.sh && grep -q '"\$prompt" "\$MILL_MODEL"' tools/mill/worker.sh \
  || { echo "FAIL: the mill worker does not send MILL_MODEL"; exit 1; }
echo "PASS: no shipped default names a retired model"
# No model id is a default (RULES/07-A): the offline roles and the forge lane take the seat's local model.
got="$(YMIR_LOCAL_MODEL=llama-swap/seat-chosen python3 -c "
import sys; sys.path.insert(0, 'bin/fleet'); import work
m, roles, out = work.merged({}, 'offline')
print(roles['worker']['model'], roles['triage']['model'], out['modes']['fleet']['lanes']['forge']['model'])")"
[ "$got" = "llama-swap/seat-chosen llama-swap/seat-chosen llama-swap/seat-chosen" ] \
  || { echo "FAIL: the offline roles do not take the seat's local model: $got"; exit 1; }
echo "PASS: the local roles resolve the seat's model, not a literal"
