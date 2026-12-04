#!/usr/bin/env bash
# permissions-write.sh — Claude Code PreToolUse(Write|Edit|MultiEdit): an agent never widens its own permissions
# (plan 394, design point 4).
#
# The operator's permissions file (`<home>/config/permissions.yaml`, or $YMIR_PERMISSIONS) is written only from the
# operator's own surface: his editor, his terminal, his click. An agent's write to it is DENIED, and the reason names
# the road an agent takes instead: a decision in the ledger (bin/agents/decision.sh ask … --kind judgement), which he
# answers. Any other path passes (this hook prints nothing for it). If neither jq nor python3 exists it exits 0:
# a broken guard is named by the install's wiring check, never turned into a dead seat.
input="$(cat)"
command -v python3 >/dev/null 2>&1 || exit 0
YMIR_HOOK_INPUT="$input" exec python3 - <<'PY'
import json, os, sys
try:
    doc = json.loads(os.environ.get("YMIR_HOOK_INPUT") or "{}")
except ValueError:
    sys.exit(0)
path = str(((doc.get("tool_input") or {}).get("file_path")) or "")
if not path:
    sys.exit(0)
real = os.path.realpath(os.path.expanduser(path))
targets = set()
if os.environ.get("YMIR_PERMISSIONS"):
    targets.add(os.path.realpath(os.path.expanduser(os.environ["YMIR_PERMISSIONS"])))
if os.environ.get("YMIR_HOME"):
    targets.add(os.path.realpath(os.path.join(os.environ["YMIR_HOME"], "config", "permissions.yaml")))
if real not in targets and not real.endswith(os.sep + os.path.join("config", "permissions.yaml")):
    sys.exit(0)
reason = ("The permissions file is the operator's own (plan 394): an agent never writes it, so it cannot widen what "
          "it may do. Propose the change as a decision instead: bash \"$HOME/ymir/bin/agents/decision.sh\" ask "
          "\"<the change>\" --recommend \"<the exact lines>\" --why \"<reason>\" --kind judgement — he answers it, "
          "and he edits the file himself.")
print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                         "permissionDecisionReason": reason}}))
PY
