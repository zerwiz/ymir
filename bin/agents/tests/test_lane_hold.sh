#!/usr/bin/env bash
# test_lane_hold.sh — a capped model lane holds the errand instead of killing it (plan 437).
#
# Proves, with a throwaway home and stub binaries (no live seat, no network):
#   · catalog.sh records a lane's state and loses a cap once its reset time passes
#   · catalog.sh reads a reason from the first refusal and records the reset time
#   · a model the catalogue lacks is refused with the nearest listed model named
#   · eindri-start.sh holds a capped errand at state/held/<id> with its reset time,
#     tells the helm once, and opens no seat or worktree
#   · lane-hold.sh release starts the held errand when its lane opens and removes the record
#
# Exit: 0 pass · 1 fail.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
CATALOG="$ROOT/bin/model/catalog.sh"
HOLD="$ROOT/bin/agents/lane-hold.sh"
START="$ROOT/bin/agents/eindri-start.sh"

T="$(mktemp -d "${TMPDIR:-/tmp}/lane-hold.XXXXXX")"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/home"
export YMIR_STATE_DIR="$T/home/state"
unset BROKK_STATE_OVERRIDE BROKK_CONFIG_OVERRIDE BROKK_DATA_OVERRIDE BROKK_HOME BROKK_ROOT_OVERRIDE YMIR_CONFIG_OVERRIDE YMIR_DATA_DIR YMIR_SETTINGS_DIR YMIR_MODEL_LANES_FILE
export YMIR_LANE_HOLD_PANE_DIR="$T/panes"
mkdir -p "$YMIR_HOME/config" "$YMIR_STATE_DIR"

cat >"$T/pi" <<'PI'
#!/usr/bin/env bash
if [ "${1-}" = "--list-models" ]; then
  printf 'provider model context max\nopencode-go deepseek-v4.1-flash 1M 384K\nllama-swap qwen3.5-9b@q4_k_s 131K 16K\n'
elif [ "${1-}" = "--version" ]; then echo 1.0; fi
PI
chmod +x "$T/pi"
export PI_BIN="$T/pi"

cat >"$YMIR_HOME/config/agents.yaml" <<'YAML'
version: 1
harness: { local: pi, online: pi, local_providers: [llama-swap] }
default_model: opencode-go/deepseek-v4.1-flash
agents:
  developer: { model: opencode-go/deepseek-v4.1-flash }
YAML
cat >"$YMIR_HOME/config/models-allowed.yaml" <<'YAML'
version: 1
allow:
  - opencode-go/deepseek-v4.1-flash
  - claude/claude-sonnet-5-5
defaults: { claude: claude-sonnet-5-5 }
grants: []
YAML

pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n      %s\n' "$1" "$2"; }

# ── 1. lane mapping and state ────────────────────────────────────────────────
[ "$("$CATALOG" --lane-of claude)" = "claude" ] && ok "claude harness maps to the claude lane" \
  || bad "claude lane mapping" "$("$CATALOG" --lane-of claude)"
[ "$("$CATALOG" --lane-of pi opencode-go/deepseek-v4.1-flash)" = "opencode-go" ] && ok "a hosted model maps to its provider lane" \
  || bad "hosted lane mapping" "$("$CATALOG" --lane-of pi opencode-go/deepseek-v4.1-flash)"

out="$("$CATALOG" --lane-set claude capped --until 2030-01-01T00:00:00Z --detail 'weekly limit' 2>&1)" && printf '%s' "$out" | grep -q '"capped"' && ok "a capped lane is recorded" || bad "set capped" "$out"
"$CATALOG" --lane-open claude >/dev/null 2>&1 && bad "a capped lane must not open" "exit 0" || ok "a capped lane is closed to seating"
out="$("$CATALOG" --lane-state claude 2>&1)"; printf '%s' "$out" | grep -q '2030-01-01T00:00:00Z' && ok "the reset time is kept with the cap" || bad "reset time kept" "$out"

# expired cap opens again
"$CATALOG" --lane-set claude capped --until 2000-01-01T00:00:00Z --detail old >/dev/null 2>&1
"$CATALOG" --lane-open claude >/dev/null 2>&1 && ok "an expired cap opens the lane again" || bad "expired cap" "lane stayed closed"
"$CATALOG" --lane-state claude | grep -q '"up"' && ok "an expired cap reads as up" || bad "expired state" "$("$CATALOG" --lane-state claude)"

# refusal parsing
"$CATALOG" --lane-refusal opencode-go --text "429 GoUsageLimitError: hit your weekly limit, try again in 2 hours" >/dev/null 2>&1 \
  && ok "a first refusal caps the lane" || bad "refusal detection" "no cap recorded"
"$CATALOG" --lane-open opencode-go >/dev/null 2>&1 && bad "refused lane must be closed" "open" || ok "the refused lane is closed"
"$CATALOG" --lane-refusal opencode-go --text "hello, a normal answer" >/dev/null 2>&1 && bad "a normal answer is not a refusal" "capped" || ok "ordinary text is not a refusal"
"$CATALOG" --lane-set opencode-go up >/dev/null

# ── 2. unknown model names refuse with the nearest listed ────────────────────
out="$("$CATALOG" --require opencode-go/deepseek-v4.1-flash --harness pi 2>&1)" && ok "a listed model passes the door" || bad "listed model refused" "$out"
out="$("$CATALOG" --require opencode-go/deepseek-v4-pro --harness pi 2>&1)"; rc=$?
[ "$rc" != 0 ] && printf '%s' "$out" | grep -q 'opencode-go/deepseek-v4.1-flash' \
  && ok "an unknown model refuses and names the nearest listed model" || bad "unknown model refusal" "$out"
out="$("$CATALOG" --require anthropic/claude-sonnet-5-5 --harness claude 2>&1)" && ok "an allowed Claude model passes the door" || bad "allowed Claude model refused" "$out"

# ── 3. lane-hold queue: hold, wake once, release when open ───────────────────
"$CATALOG" --lane-set opencode-go capped --until 2030-01-01T00:00:00Z --detail 'test cap' >/dev/null
"$HOLD" check pi opencode-go/deepseek-v4.1-flash >/dev/null 2>&1; rc=$?
[ "$rc" = 3 ] && ok "lane-hold check refuses a capped lane with exit 3" || bad "lane-hold check" "exit $rc"

cat >"$T/replay.sh" <<'REPLAY'
#!/usr/bin/env bash
printf '%s|%s\n' "${YMIR_HELD_LABEL:-}" "$*" >> "$1"
exit 0
REPLAY
chmod +x "$T/replay.sh"
"$HOLD" hold demo-held opencode-go 2030-01-01T00:00:00Z "capped · test" --kind start --cwd "$T" -- "$T/replay.sh" "$T/replay.log" >/dev/null
[ -f "$YMIR_STATE_DIR/held/demo-held" ] && ok "a held errand is written to state/held/<id>" || bad "held record" "missing"
"$HOLD" hold demo-held opencode-go 2030-01-01T00:00:00Z "capped · test" --kind start --cwd "$T" -- "$T/replay.sh" "$T/replay.log" >/dev/null
n="$(grep -c 'HELD' "$YMIR_STATE_DIR/.wake-queue" 2>/dev/null || true)"
[ "${n:-0}" = 1 ] && ok "the helm is told once even when hold runs twice" || bad "wake once" "HELD lines=$n"
"$HOLD" release >/dev/null 2>&1
[ -f "$YMIR_STATE_DIR/held/demo-held" ] && ok "release leaves a held errand while its lane is capped" || bad "release while capped" "record removed"
[ ! -s "$T/replay.log" ] && ok "the replay did not run while the lane was capped" || bad "replay while capped" "$(cat "$T/replay.log" 2>/dev/null)"
"$CATALOG" --lane-set opencode-go up >/dev/null
"$HOLD" release >/dev/null 2>&1
[ ! -f "$YMIR_STATE_DIR/held/demo-held" ] && ok "release removes the held record once the errand starts" || bad "release removal" "record still there"
grep -q '^demo-held|' "$T/replay.log" 2>/dev/null && ok "release runs the replay with the held errand id" || bad "replay label" "$(cat "$T/replay.log" 2>/dev/null)"

# ── 4. eindri-start holds a capped errand before seating ─────────────────────
"$CATALOG" --lane-set opencode-go capped --until 2030-01-01T00:00:00Z --detail 'weekly cap' >/dev/null
mkdir -p "$T/bin"
cat >"$T/bin/herdr" <<'HERDR'
#!/usr/bin/env bash
if [ "${1-}" = "--version" ]; then echo "herdr 0.9.0"; fi
exit 0
HERDR
cat >"$T/bin/hdr" <<'HDRA'
#!/usr/bin/env bash
exit 0
HDRA
chmod +x "$T/bin/herdr" "$T/bin/hdr"
cp "$T/pi" "$T/bin/pi"; chmod +x "$T/bin/pi"
out="$(PATH="$T/bin:$PATH" bash "$START" "write OK to a file and stop" --role developer --model opencode-go/deepseek-v4.1-flash --kind pi 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q '"held"' && ok "eindri-start holds a capped errand and exits 0" || bad "eindri-start hold" "rc=$rc $out"
heldfile="$(ls "$YMIR_STATE_DIR/held"/developer-* 2>/dev/null | head -1)"
[ -n "$heldfile" ] && grep -q '2030-01-01T00:00:00Z' "$heldfile" && ok "the held record keeps the lane reset time" || bad "held record reset time" "$heldfile"
grep -q 'HELD' "$YMIR_STATE_DIR/.wake-queue" && ok "the helm is woken for the held errand" || bad "held wake" "no HELD line"
[ ! -e "$T/home/.yggdrasil" ] && ok "no worktree is made for a held errand" || bad "worktree made" "$T/home/.yggdrasil"

# ── 5. einherjar-spawn holds a capped errand before a worktree ───────────────
mkdir -p "$YMIR_HOME/hodd/data/spawnheld" "$T/proj"
cat >"$YMIR_HOME/hodd/data/spawnheld/brief.md" <<'BRIEF'
# Task
Write OK.

Delivery contract: mode=local-only
BRIEF
git -C "$T/proj" init -q
out="$(PATH="$T/bin:$PATH" YMIR_REPLY_TO_OPTIONAL=1 bash "$ROOT/bin/agents/einherjar-spawn.sh" spawnheld "$T/proj" \
  --mode local-only --harness pi --model opencode-go/deepseek-v4.1-flash --backend herdr 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'held' && ok "einherjar-spawn holds a capped errand" || bad "einherjar-spawn hold" "rc=$rc $out"
[ -f "$YMIR_STATE_DIR/held/spawnheld" ] && ok "the spawn hold record lands in state/held/<id>" || bad "spawn hold record" "missing"
[ ! -e "$T/proj/.yggdrasil" ] && ok "no worktree is cut for a spawned held errand" || bad "spawn worktree made" "$T/proj/.yggdrasil"

# ── 6. a pane's first refusal is recorded through the probe ──────────────────
mkdir -p "$T/panes"
printf "You've hit your weekly limit, resets in 2 hours\n" >"$T/panes/w1:p1.log"
"$HOLD" probe claude "w1:p1" herdr >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok "the pane refusal is recognised" || bad "pane refusal probe" "exit $rc"
"$CATALOG" --lane-open claude >/dev/null 2>&1 && bad "pane refusal caps the lane" "still open" || ok "the first refusal caps the lane through the probe"
"$CATALOG" --lane-state claude | grep -q '"capped"' && ok "the probed lane reads capped with a reset time" || bad "probed lane state" "$("$CATALOG" --lane-state claude)"

printf '\nlane hold: %s ok / %s fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
