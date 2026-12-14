#!/usr/bin/env bash
# test_breaker_doors.sh — the breaker (plan 304 phase 4) holds BELOW the agent, in the doors that run the loops.
#   1. a worker whose session repeats one call three times is stopped: interrupted, `blocked: no progress`, one wake
#   2. an answer filed as an issue comment is posted once, however often it is retried
#   3. the same wake, still undrained, is queued once
#   4. a flip to the release already running and restarted is a no-op, and keeps the rollback target
# Everything is a throwaway: state, HOME, releases, a fake gh and a stop door that only records.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
command -v node >/dev/null 2>&1 || { printf 'skip: node is not on PATH; the session reader needs it\n'; exit 0; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/user" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state"
unset BROKK_STATE_OVERRIDE BROKK_MACHINE_STATE_DIR YMIR_BREAKER_DIR
mkdir -p "$HOME" "$YMIR_STATE_DIR" "$T/panes" "$T/wt" "$T/bin"

# ── 1. no progress ──────────────────────────────────────────────────────────
printf 'id=looper\nbackend=herdr\nharness=pi\nwindow=w9:p1\nworktree=%s\n' "$T/wt" >"$YMIR_STATE_DIR/looper.meta"
printf 'working: forging\n' >"$YMIR_STATE_DIR/looper.status"
printf 'busy screen\n' >"$T/panes/looper.log"
mkdir -p "$HOME/.pi/agent/sessions/w"
python3 - "$T/wt" "$HOME/.pi/agent/sessions/w/s.jsonl" <<'PY'
import json, sys
rows = [{"type": "session", "version": 3, "id": "s", "timestamp": "2026-01-01T00:00:00Z", "cwd": sys.argv[1]}]
for n in range(3):
    rows.append({"type": "message", "id": f"a{n}", "parentId": None, "timestamp": "2026-01-01T00:00:01Z",
                 "message": {"role": "assistant", "model": "m", "content": [
                     {"type": "toolCall", "id": f"c{n}", "name": "bash", "arguments": {"command": "ls"}}]}})
open(sys.argv[2], "w").write("".join(json.dumps(r, separators=(",", ":")) + "\n" for r in rows))
PY
sweep() { YMIR_STALL_PANE_DIR="$T/panes" YMIR_STALL_STOP_CMD="$T/stops" YMIR_STALL_SEND=0 YMIR_STALL_NOTIFY=0 \
  bash "$ROOT/bin/agents/eindri-stall.sh" sweep looper 2>&1; }
out="$(sweep)"
grep -q 'no progress' <<<"$out" && good "a repeating worker is judged BLOCKED" || bad "not blocked" "$out"
[ "$(tail -1 "$YMIR_STATE_DIR/looper.status" | cut -c1-20)" = "blocked: no progress" ] && good "its status says blocked: no progress" \
  || bad "status" "$(tail -1 "$YMIR_STATE_DIR/looper.status")"
[ "$(grep -c . "$T/stops" 2>/dev/null)" = 1 ] && good "its turn is interrupted" || bad "no stop was sent"
sweep >/dev/null
[ "$(grep -c 'blocked on looper' "$YMIR_STATE_DIR/.wake-queue")" = 1 ] && [ "$(grep -c . "$T/stops")" = 1 ] \
  && good "a second sweep does not stop or wake again" || bad "the second sweep acted again"

# ── 2. one comment ──────────────────────────────────────────────────────────
printf '#!/usr/bin/env bash\necho "$*" >>"%s/gh.log"\n' "$T" >"$T/bin/gh"; chmod +x "$T/bin/gh"
comment() { ( export PATH="$T/bin:$PATH"; STATE="$YMIR_STATE_DIR" HERE="$ROOT/bin/agents" ID_NOW=e1
  eval "$(sed -n '/^comment_once() {/,/^}/p' "$ROOT/bin/agents/answer.sh")"; comment_once 'o/r#4' 'done: it works' ); }
comment && comment && [ "$(grep -c . "$T/gh.log")" = 1 ] && good "a re-run comment is a no-op" || bad "the comment" "$(cat "$T/gh.log" 2>/dev/null)"

# ── 3. one wake ─────────────────────────────────────────────────────────────
: >"$YMIR_STATE_DIR/.wake-queue"
( . "$ROOT/bin/agents/eindri-wake-lib.sh"; EINDRI_STATE="$YMIR_STATE_DIR"
  eindri_queue_wake "seat x is dead" report; eindri_queue_wake "seat x is dead" report; eindri_queue_wake "seat y is dead" report )
[ "$(grep -c . "$YMIR_STATE_DIR/.wake-queue")" = 2 ] && good "the same undrained wake is queued once" \
  || bad "wakes" "$(cat "$YMIR_STATE_DIR/.wake-queue")"

# ── 4. one flip ─────────────────────────────────────────────────────────────
export YMIR_RELEASES="$T/rel" YMIR_RUNTIME_DIR="$T/pin"
for sha in aaaa bbbb; do
  mkdir -p "$T/rel/releases/$sha/bin/engine"; : >"$T/rel/releases/$sha/.release-proved"
  printf '#!/usr/bin/env bash\necho %s >>"%s/restarts"\n' "$sha" "$T" >"$T/rel/releases/$sha/bin/engine/release-services.sh"
  chmod +x "$T/rel/releases/$sha/bin/engine/release-services.sh"
done
flip() { bash "$ROOT/bin/engine/release.sh" flip "$1" 2>&1; }
flip aaaa >/dev/null; flip bbbb >/dev/null; again="$(flip bbbb)"
grep -q 'no-op' <<<"$again" && [ "$(grep -c bbbb "$T/restarts")" = 1 ] && good "a second flip restarts nothing and says so" \
  || bad "the second flip" "$again / $(cat "$T/restarts" 2>/dev/null)"
grep -q 'aaaa$' "$T/rel/previous" && good "the rollback target survives it" || bad "previous" "$(cat "$T/rel/previous" 2>/dev/null)"
flip aaaa >/dev/null; flip bbbb >/dev/null
[ "$(grep -c bbbb "$T/restarts")" = 2 ] && good "going away and back restarts again" || bad "flip back" "$(cat "$T/restarts")"

printf '%s ok, %s failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
