#!/usr/bin/env bash
# The ward for a council seat on the Claude Code CLI (bin/pi/logretta_claude.py).
#
# No model, no herdr server and no real home: a throwaway home, and stubs for herdr, claude and the pane road.
#   1. the stack: no `harness` means pi; a bad harness or a claude seat on a foreign model refuses before a pane
#   2. the launch lines: the pi seat's is unchanged, the claude seat's is the seat verb
#   3. a claude seat end to end: read tools only, nothing inherited, a room line typed in, the answer in the record
#   4. a person's own prompt in the pane is not posted
#   5. a sitting's claude seat (logretta_seat.py --harness claude) returns its result
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$here/../../.." && pwd)"
ok=0; fail=0
t() { local n=$1; shift; if "$@" >"$W/.out" 2>&1; then ok=$((ok+1)); printf 'ok   %s\n' "$n"; else fail=$((fail+1)); printf 'FAIL %s\n' "$n"; sed -n 1,12p "$W/.out" | sed 's/^/     /'; fi; }
bad() { printf '%s\n' "$*" >&2; return 1; }

W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
H="$W/home"; mkdir -p "$H/config" "$H/hodd/identity/assistant" "$H/state/assistant/rooms" "$W/bin" "$W/user"

stack() {  # <mimir's model> <mimir's harness>
  cat >"$H/config/logretta-stack.yaml" <<YAML
name: test-council
arbiter: mimir
slots:
  - name: huginn
    model: test/pi-model
    lens: cost
    rail: hosted
  - name: mimir
    model: $1
    lens: architect
    rail: hosted
    harness: $2
YAML
}
cat >"$H/hodd/identity/assistant/rooms.yaml" <<'YAML'
rooms:
- id: test-room
  members: [allfather]
  agents: [huginn, mimir]
  addressed_only: true
  rate_per_hour: 10
YAML
room_file="$H/state/assistant/rooms/test-room.jsonl"

cat >"$W/bin/herdr" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$HERDR_LOG"
case "$1 $2" in
  "workspace create") echo '{"result":{"root_pane":{"pane_id":"w1:p1"}}}' ;;
  "pane split") echo '{"result":{"pane":{"pane_id":"w1:p2"}}}' ;;
esac
STUB

# The stub claude: records its argv, then does what Claude Code does with --settings — SessionStart, then for the
# line typed into it UserPromptSubmit and Stop. In -p mode it speaks stream-json.
cat >"$W/bin/claude" <<'STUB'
#!/usr/bin/env python3
import json, os, subprocess, sys, time
argv = sys.argv[1:]
open(os.environ["CLAUDE_LOG"], "w").write("\n".join(argv) + "\n")
if "-p" in argv:
    sys.stdin.read()
    print(json.dumps({"type": "assistant", "message": {"content": [{"type": "text", "text": "reading"}]}}))
    print(json.dumps({"type": "result", "is_error": False, "result": "SITTING: the seam holds."}))
    sys.exit(0)
hooks = json.load(open(argv[argv.index("--settings") + 1]))["hooks"]
def fire(event, doc):
    subprocess.run(hooks[event][0]["hooks"][0]["command"], shell=True, input=json.dumps(doc), text=True, check=True)
fire("SessionStart", {})
typed = os.environ["TYPED"]
for _ in range(200):
    if os.path.exists(typed):
        break
    time.sleep(0.05)
else:
    sys.exit("nothing was typed into the seat")
fire("UserPromptSubmit", {"prompt": open(typed).read()})
fire("Stop", {"last_assistant_message": "CLAUDE: the seam is in the room record."})
fire("UserPromptSubmit", {"prompt": "a person's own question"})
fire("Stop", {"last_assistant_message": "PRIVATE: for the person at the pane"})
STUB

cat >"$W/bin/send" <<'STUB'
#!/usr/bin/env bash
printf '%s' "${@: -1}" >"$TYPED.part" && mv "$TYPED.part" "$TYPED"
STUB
chmod +x "$W/bin/"*

run() {  # <env…> <command…> in the fenced home
  env -i HOME="$W/user" YMIR_HOME="$H" PATH="$W/bin:/usr/bin:/bin" TERM=dumb \
    HERDR_LOG="$W/herdr.log" CLAUDE_LOG="$W/claude.argv" TYPED="$W/typed" \
    LOGRETTA_CLAUDE="$W/bin/claude" LOGRETTA_SEND="$W/bin/send" ROOM_TAP_POLL_MS=50 "$@"
}

case_stack() {
  stack anthropic/claude-sonnet-5-5 claude
  local rows; rows="$(run python3 "$SRC/bin/pi/logretta_claude.py" seats "$H/config/logretta-stack.yaml")" || bad "good stack refused"
  grep -qP '^huginn\ttest/pi-model\tcost\tpi$' <<<"$rows" || bad "no harness did not mean pi: $rows"
  grep -qP '^mimir\tanthropic/claude-sonnet-5-5\tarchitect\tclaude$' <<<"$rows" || bad "claude row lost: $rows"
  stack opus claude
  run python3 "$SRC/bin/pi/logretta_claude.py" seats "$H/config/logretta-stack.yaml" >/dev/null || bad "an alias was refused"
  local model harness
  for model in "test/other claude" "anthropic/claude-sonnet-5-5 codex"; do
    read -r model harness <<<"$model"
    stack "$model" "$harness"; rm -f "$W/herdr.log"
    run bash "$SRC/bin/pi/logretta-panes.sh" up --room test-room >"$W/out" 2>&1
    [ $? = 3 ] || bad "$model/$harness was not refused: $(cat "$W/out")"
    [ ! -e "$W/herdr.log" ] || bad "a pane was raised before the refusal"
  done
  return 0
}
t "1 the stack: default pi, and a bad claude row refuses before a pane" case_stack

case_launch_lines() {
  stack anthropic/claude-sonnet-5-5 claude; rm -f "$W/herdr.log"
  run bash "$SRC/bin/pi/logretta-panes.sh" up --room test-room >"$W/out" 2>&1 || bad "up failed: $(cat "$W/out")"
  grep -q "^pane run w1:p1 env YMIR_HOME=$H ROOM_TAP_AGENT=huginn COUNCIL_LENS=cost pi --name huginn --model test/pi-model --append-system-prompt $SRC/.agents/agents/huginn-researcher.md$" "$W/herdr.log" \
    || bad "pi launch line: $(grep 'pane run' "$W/herdr.log")"
  grep -q "^pane run w1:p2 env YMIR_HOME=$H python3 $SRC/bin/pi/logretta_claude.py seat --room test-room --seat mimir --model anthropic/claude-sonnet-5-5 --lens architect --persona $SRC/.agents/agents/mimir-planner.md$" "$W/herdr.log" \
    || bad "claude launch line: $(grep 'pane run' "$W/herdr.log")"
}
t "2 the launch lines, one pi and one claude" case_launch_lines

case_seat_end_to_end() {
  rm -f "$room_file" "$W/typed"
  # the line is said once the seat listens: a tap hears only what is said while it sits
  ( for _ in $(seq 200); do [ -e "$H/state/council/seats/test-room.mimir/ready" ] && break; sleep 0.05; done
    run bash "$SRC/systems/skirnir/services/room.sh" append --room test-room --speaker allfather --addressed mimir \
      --text "where is the seam?" >/dev/null ) &
  rm -rf "$H/state/council/seats"
  run HERDR_PANE_ID=w1:p2 timeout 30 python3 "$SRC/bin/pi/logretta_claude.py" seat --room test-room --seat mimir \
    --model anthropic/claude-sonnet-5-5 --lens architect --persona "$SRC/.agents/agents/mimir-planner.md" \
    >"$W/out" 2>&1 || bad "the seat exited $?: $(cat "$W/out")"
  wait
  local argv; argv="$(tr '\n' ' ' <"$W/claude.argv")"
  case "$argv" in
    "--model claude-sonnet-5-5 --tools Read,Grep,Glob --permission-mode dontAsk --setting-sources  --strict-mcp-config --append-system-prompt-file "*) ;;
    *) bad "claude argv: $argv" ;;
  esac
  grep -q 'read and search the tree, and nothing else' "$H/state/council/seats/test-room.mimir/prompt.md" || bad "no charter"
  grep -q '^ROOM MESSAGE \[room test-room line 1\] from allfather\.' "$W/typed" || bad "typed: $(cat "$W/typed")"
  python3 - "$room_file" <<'PY' || bad "room record: $(cat "$room_file")"
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1])]
assert len(rows) == 2, rows
a = rows[1]
assert (a["speaker"], a["addressed"], a["in_reply_to"]) == ("mimir", ["allfather"], 1), a
assert a["text"].startswith("CLAUDE:"), a
PY
}
t "3-4 a claude seat answers into the record; a person's own turn is not posted" case_seat_end_to_end

case_sitting() {
  local out
  out="$(printf 'judge it' | run python3 "$SRC/bin/pi/logretta_seat.py" ask --seat mimir --model opus --harness claude \
    --sitting "$W/sitting" --timeout 20 2>"$W/err")" || bad "ask exited $?: $(cat "$W/err")"
  [ "$out" = "SITTING: the seam holds." ] || bad "answer: $out"
  grep -qx -- '-p' "$W/claude.argv" || bad "not print mode"
  grep -qx 'Read,Grep,Glob' "$W/claude.argv" || bad "not read-only: $(cat "$W/claude.argv")"
}
t "5 a sitting's claude seat returns its result" case_sitting

printf '\n%s passed, %s failed\n' "$ok" "$fail"
[ "$fail" -eq 0 ]
