#!/usr/bin/env bash
# test_capability_cards.sh — one card registry, read by every door (plan 385).
# A scratch tree and a scratch home; the real home and its usage count are never touched.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
has()  { if grep -qF -- "$2" <<<"$3"; then good "$1"; else bad "$1" "$3"; fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" PYTHONDONTWRITEBYTECODE=1; mkdir -p "$YMIR_HOME/config" "$YMIR_STATE_DIR"
DOOR="$ROOT/bin/gates/capabilities.sh"
CARDS="$ROOT/bin/gates/capability_cards.py"
HOOK="$ROOT/.claude/hooks/find-before-forge.sh"

# ── the real tree ────────────────────────────────────────────────────────────
o="$(bash "$DOOR" find "tell the other machine" --limit 1)"
has "'tell the other machine' finds fleet-tell first" '"fleet-tell"' "$o"
if o="$(python3 "$CARDS" check)"; then good "every card in the tree is well formed"; else bad "tree cards" "$o"; fi
has "a look through a door is counted" '"door": "cli"' "$(cat "$YMIR_STATE_DIR/capability-usage.jsonl" 2>/dev/null)"
o="$(bash "$DOOR" before-write "$T/x/bin/fleet/tell-other-machine.sh" --purpose "tell the other machine something")"
has "a stand-in duplicate is shown the existing door" "fleet-tell" "$o"
o="$(printf '{"tool_name":"Write","tool_input":{"file_path":"%s","content":"#!/usr/bin/env bash\\n# message-agent.sh — message an agent on another machine\\n"}}' "$T/x/bin/message-agent.sh" \
     | CLAUDE_PROJECT_DIR="$ROOT" bash "$HOOK")"
if python3 -c 'import json,sys; c=json.loads(sys.argv[1])["hookSpecificOutput"]["additionalContext"]; assert "fleet-tell" in c and "carries its card" in c' "$o" 2>/dev/null
then good "the Claude hook returns the matches as context"; else bad "hook context" "$o"; fi
o="$(printf '{"tool_input":{"file_path":"%s","content":"x"}}' "$ROOT/bin/fleet/fleet-tell.sh" | CLAUDE_PROJECT_DIR="$ROOT" bash "$HOOK")"; rc=$?
if [ "$rc" = 0 ] && [ -z "$o" ]; then good "an edit of an existing script is silent"; else bad "existing script silent" "$o"; fi
printf 'not json "file_path"' | CLAUDE_PROJECT_DIR="$ROOT" bash "$HOOK" >/dev/null 2>&1; rc=$?
if [ "$rc" = 0 ]; then good "a broken call never blocks a write"; else bad "hook never blocks" "rc=$rc"; fi

# ── a private shelf in the home, same format ─────────────────────────────────
mkdir -p "$YMIR_HOME/shelf/tools"
cat >"$YMIR_HOME/shelf/tools/clips.sh" <<'S'
#!/usr/bin/env bash
# card:
#   id: render-clips
#   does: render clips from stills
#   when: render the clips; make video from stills
#   run: tools/clips.sh <shots>
#   effect: gpu, write
# end card
S
echo "shelf" >"$YMIR_HOME/config/card-roots"
o="$(bash "$DOOR" find "render the clips")"
has "a card on a home shelf is found by the same door" '"render-clips"' "$o"
rm "$YMIR_HOME/config/card-roots"

# ── a scratch tree: what check refuses and what audit only reports ───────────
R="$T/tree"; mkdir -p "$R/bin/x"
cat >"$R/bin/x/bad.sh" <<'S'
#!/usr/bin/env bash
# card:
#   id: Bad_Id
#   does: a door
#   effect: explode
#   run: bin/x/gone.sh
#   test: bin/x/tests/none.sh
#   colour: red
# end card
S
printf '#!/usr/bin/env bash\n# no card here\n' >"$R/bin/x/bare.sh"
o="$(YMIR_CARDS_ROOT="$R" python3 "$CARDS" check)"; rc=$?
if [ "$rc" = 1 ]; then good "a malformed card is refused"; else bad "refused" "$o"; fi
for w in "'when' is missing" "not lower-case" "effect 'explode'" "bin/x/tests/none.sh" "not a card field" "bin/x/gone.sh"; do
  has "check names: $w" "$w" "$o"
done
o="$(YMIR_CARDS_ROOT="$R" python3 "$CARDS" audit)"; rc=$?
if [ "$rc" = 0 ]; then has "audit reports a door with no card and refuses nothing" '"x","1"' "$o"; else bad "audit report-only" "$o"; fi

# ── the generated register is valid UTF-8 ───────────────────────────────────
# The job line is cut at 72 bytes under LC_ALL=C; `cut -c` counted bytes and split a multibyte character,
# so a fragment carried invalid UTF-8 and every reader that decoded it crashed (2026-12-15).
badf="$(python3 - <<'PY'
import glob
for p in sorted(glob.glob(".agents/assets/agents/capabilities/*.md")):
    try:
        open(p, "rb").read().decode("utf-8")
    except UnicodeDecodeError:
        print(p)
PY
)"
if [ -z "$badf" ]; then good "every generated capability fragment is valid UTF-8"; else bad "a fragment is not valid UTF-8" "$badf"; fi

printf '\ncapability cards: %s ok, %s failed\n' "$ok" "$fail"; [ "$fail" = 0 ]
