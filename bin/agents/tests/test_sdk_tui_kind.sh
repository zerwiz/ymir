#!/usr/bin/env bash
# test_sdk_tui_kind.sh — a kind the home names is seated by the sdk-tui adapter, on every road that takes a kind.
#
# A stand-in program plays the SDK-built terminal agent: it answers --help and --version, records `trust` and
# `extensions grant`, and nothing else. The kind's name, program and prefix come from a scratch home's
# config/harness-kinds, so no private name is written here.
#
# FENCED: a scratch HOME, XDG config and state, and YMIR_HOME. No real pane, seat, permissions file or home is touched.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$(printf '%s' "$2" | tail -c 900)"; }
has()  { grep -qF -- "$2" <<<"$1"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

while IFS= read -r v; do unset "$v"; done < <(env | sed -n 's/^\(\(YMIR\|BROKK\|HERDR\|SDKT\)[A-Z0-9_]*\)=.*/\1/p')
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state" XDG_CONFIG_HOME="$T/home/.config" YMIR_HOME="$T/home/ymir"
export YMIR_STATE_DIR="$YMIR_HOME/state" YMIR_SETTINGS_DIR="$YMIR_HOME/config"
mkdir -p "$YMIR_STATE_DIR" "$YMIR_SETTINGS_DIR" "$XDG_CONFIG_HOME/sdkt" "$T/bin" "$T/seat"
export CALLS="$T/calls"
L="$ROOT/bin/seat/sdk-tui-launcher.sh"; K="$ROOT/bin/seat/harness-kind.sh"

cat >"$T/bin/sdkt-real" <<'S'
#!/usr/bin/env bash
case "${1:-}" in
  --help) echo "usage: --claude-code --mode MODE --sandbox MODE --prompt-template P --login NAME" ;;
  --version) echo "sdkt 0.0.1" ;;
  trust|extensions) printf '%s\n' "$*" >>"$CALLS" ;;
  *) printf 'run %s\n' "$*" >>"$CALLS" ;;
esac
S
printf '#!/bin/sh\nexec "$(dirname "$0")/sdkt-real" "$@"\n' >"$T/bin/sdkt"
chmod +x "$T/bin/sdkt-real" "$T/bin/sdkt"
export PATH="$T/bin:$PATH"
printf '# test kinds\nmykind sdk-tui sdkt SDKT sdkt run the test installer\n' >"$YMIR_SETTINGS_DIR/harness-kinds"

# 1. the resolver: built-ins answer themselves, the home's kind its adapter, an unknown kind is refused
[ "$("$K" adapter pi)" = pi ] && good "a built-in kind is its own adapter" || bad "built-in adapter"
[ "$("$K" adapter mykind)" = sdk-tui ] && good "the home's kind resolves to sdk-tui" || bad "home kind adapter"
"$K" resolve nope >/dev/null 2>&1; [ $? = 1 ] && good "an unknown kind is refused (exit 1)" || bad "unknown kind"
out="$("$K" comms)"; has "$out" sdkt && has "$out" sdkt-real && good "comms names the program and the one it execs" || bad "comms" "$out"

# 2. the model road: Claude Code by weight, refusals for another harness's token and an unlisted OpenCode one
out="$("$L" model --kind mykind 2>&1)"; rc=$?
[ $rc = 0 ] && has "$out" "claude-code" && good "no model: the Claude Code road" || bad "default road" "$out"
out="$("$L" model --kind mykind --effort high 2>&1)"
has "$out" "opus" && good "--effort high thinks on opus" || bad "heavy effort" "$out"
out="$("$L" model --kind mykind openai/gpt-5 2>&1)"; rc=$?
[ $rc = 3 ] && has "$out" "does not serve openai/gpt-5" && good "another harness's model is refused (exit 3)" || bad "foreign model" "$out"
PATH="$T/bin:/usr/bin:/bin" PI_BIN=/nonexistent "$L" model --kind mykind opencode-go/not-a-model >/dev/null 2>&1; rc=$?
[ $rc = 3 ] && good "an OpenCode token the catalogue does not list is refused" || bad "unlisted opencode model ($rc)"
"$L" model --kind pi >/dev/null 2>&1; [ $? = 1 ] && good "a built-in kind is not the sdk-tui launcher's" || bad "pi via sdk-tui"

# 3. an absent program is a refusal with the install hint
out="$(PATH=/usr/bin:/bin "$L" bin --kind mykind 2>&1)"; rc=$?
[ $rc = 1 ] && has "$out" "run the test installer" && good "absent program: refused with the home's install hint" || bad "absent program" "$out"

# 4. print: the line, the template, Auto confirmed, trust and the grant
git -C "$T/seat" init -q 2>/dev/null
printf '{"theme":"x","tools":{"projects":{"/elsewhere":{"mode":"ask"}}}}\n' >"$XDG_CONFIG_HOME/sdkt/permissions.json"
printf '[from script test]\nuse $HOME and ${1:-x} and $@ here\n' >"$T/brief.md"
line="$("$L" print --kind mykind --cwd "$T/seat" --brief "$T/brief.md" --name e1 2>"$T/print.err")"; rc=$?
[ $rc = 0 ] && good "print succeeds" || bad "print" "$(cat "$T/print.err")"
case "$line" in "env SDKT_EXTENSIONS_DIRS="*) good "the line opens with env and the kind's extension dir" ;; *) bad "env prefix" "$line" ;; esac
for w in --claude-code "--mode auto" "--sandbox off" "--prompt-template eindri-brief" "/.agents/harness/sdk-tui/extensions"; do
  has "$line" "$w" && good "the line carries $w" || bad "line lacks $w" "$line"
done
tf="$T/e1.sdk-tui/eindri-brief.md"
if [ -r "$tf" ] && head -1 "$tf" | grep -qx -- '---' && grep -qF 'use $$HOME and $${1:-x} and $$@ here' "$tf" && grep -qF '[from script test]' "$tf"; then
  good "the brief is a template: front matter, the stamp kept, every \$ doubled"
else bad "template" "$(cat "$tf" 2>/dev/null)"; fi
perm="$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));p=d["tools"]["projects"];e=p.get(sys.argv[2],{});print(d.get("theme"),"/elsewhere" in p,e.get("mode"),e.get("auto_confirmed"))' "$XDG_CONFIG_HOME/sdkt/permissions.json" "$(cd "$T/seat" && pwd -P)")"
[ "$perm" = "x True auto True" ] && good "Auto confirmed for the worktree; every other key kept" || bad "permissions.json" "$perm"
has "$(cat "$CALLS")" "trust $T/seat" && good "the worktree was trusted" || bad "trust" "$(cat "$CALLS")"
has "$(cat "$CALLS")" "extensions grant ymir.eindri" && good "the house extension was granted" || bad "grant" "$(cat "$CALLS")"
out="$("$L" print --kind mykind --cwd "$T/seat" --brief "$T/brief.md" --model opencode-go/x --effort high 2>&1)"; [ $? = 3 ] && good "print refuses before preparing when the model is refused" || bad "print refusal" "$out"

# 5. the stop hook: it reads the turn from the session file; it blocks an errand whose report is missing
HOOK="$ROOT/.agents/harness/sdk-tui/extensions/ymir-eindri/hooks/stop.py"
cat >"$T/ses.jsonl" <<'J'
{"kind":"header","format":1}
{"kind":"message","id":"e1","role":"user","provenance":"user","content":[{"type":"text","text":"[from agent x · herdr pane w1:p1 · m] first"}]}
{"kind":"message","id":"e2","role":"assistant","content":[{"type":"text","text":"working"}]}
{"kind":"message","id":"e3","role":"user","provenance":"tool","content":[{"type":"text","text":"tool output"}]}
{"kind":"message","id":"e4","role":"assistant","content":[{"type":"text","text":"the answer"}]}
J
out="$(python3 -c 'import importlib.util,sys
s=importlib.util.spec_from_file_location("stop",sys.argv[1]);m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
msgs,ans=m.last_turn(sys.argv[2]);print(msgs[0]["id"],ans)' "$HOOK" "$T/ses.jsonl" 2>&1)"
[ "$out" = "e1 the answer" ] && good "the hook reads the opening message and the last answer (tool results skipped)" || bad "last_turn" "$out"
: >"$YMIR_STATE_DIR/e9.replyto"
out="$(printf '{"cwd":"%s","session_id":"s","transcript_path":"","stop_hook_active":false}' "$T/seat" | YMIR_ERRAND_ID=e9 python3 "$HOOK" 2>&1)"; rc=$?
[ $rc = 2 ] && has "$out" "cannot end this errand" && good "the hook blocks the end of an errand with no report (exit 2)" || bad "guard" "$out (rc $rc)"
printf '{"cwd":"%s","session_id":"s","transcript_path":"","stop_hook_active":true}' "$T/seat" | YMIR_ERRAND_ID=e9 python3 "$HOOK" >/dev/null 2>&1
[ $? = 0 ] && good "a second stop in the turn is let go" || bad "stop_hook_active"

# 6. the engine: a home kind resolves to its adapter and launches through the one launcher
out="$(cd "$ROOT/src" && python3 -c 'import sys
from ymir_runtime import harness
s=harness.resolve(harness="mykind")
print(s.adapter, s.is_verified)
print(harness.build_launch_command(s, sys.argv[1], seat_cwd=sys.argv[2], errand_id="e2"))
try:
    harness.resolve(harness="mykind", model="openai/gpt-5"); print("NOT REFUSED")
except ValueError: print("refused")' "$T/brief.md" "$T/seat" 2>&1)"
has "$out" "sdk-tui True" && good "the engine verifies a home kind by its adapter" || bad "engine resolve" "$out"
has "$out" "env YMIR_ERRAND_ID='e2' YMIR_SEAT_NAME='e2' SDKT_EXTENSIONS_DIRS=" && good "the engine's line keeps env and carries the errand" || bad "engine line" "$out"
has "$out" "refused" && ! has "$out" "NOT REFUSED" && good "the engine refuses a model the launcher refuses" || bad "engine refusal" "$out"

printf '\n%d ok · %d failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
