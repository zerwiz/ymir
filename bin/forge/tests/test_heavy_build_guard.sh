#!/usr/bin/env bash
# test_heavy_build_guard.sh — the heavy-build guard (plan 462): a fake registry, a fake meminfo, a
# fake lane lock. The real fleet and the real machine are never read.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
G="$ROOT/bin/forge/heavy-build-guard.sh"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat >"$T/fleet.json" <<'J'
{"hosts":{"heart":{"builds":false,"lanes":2},"builder":{"builds":true}}}
J
printf 'MemTotal: 32000000 kB\nMemAvailable: 8000000 kB\n' >"$T/mem.ok"
printf 'MemTotal: 11000000 kB\nMemAvailable: 1000000 kB\n' >"$T/mem.low"
export YMIR_FLEET_REGISTRY="$T/fleet.json" YMIR_MEMINFO="$T/mem.ok"
export YMIR_GOVERNOR=off   # the strain governor is its own test (bin/fleet/tests/test_room_governor.sh)

check() {  # <host> <command> → exit code
    YMIR_THIS_HOST="$1" bash "$G" check --command "$2" >/dev/null 2>"$T/err"; echo $?
}
expect() {  # <want> <host> <command> <label>
    local got; got="$(check "$2" "$3")"
    if [ "$got" = "$1" ]; then good "$4"; else bad "$4" "want $1, got $got for: $3 ($(cat "$T/err"))"; fi
}

out="$(bash "$G" --version)"; [ "${out%% *}" = heavy-build-guard ] && good "--version answers" || bad "--version answers" "$out"

# the heart refuses every heavy build
expect 2 heart "./gradlew :app:assembleRelease" "heart: gradlew assemble is refused"
expect 2 heart "cd android && ./gradlew --no-daemon assembleDebug" "heart: gradlew after cd is refused"
expect 2 heart "flock ~/.cache/gradle-one.lock ./gradlew --no-daemon :app:assembleRelease" "heart: gradlew under flock is refused"
expect 2 heart "GRADLE_OPTS=-Xmx1g gradle build" "heart: gradle with an env prefix is refused"
expect 2 heart "npx tauri build" "heart: tauri build is refused"
expect 2 heart "cargo tauri build --bundles deb" "heart: cargo tauri build is refused"
expect 2 heart "pnpm exec next build" "heart: next build is refused"
expect 2 heart "bash -lc './gradlew assembleRelease'" "heart: gradlew inside bash -lc is refused"
expect 2 heart "bin/heavy-slot.sh run -- ./gradlew build" "heart: even under a lane, the heart does not build"
grep -q 'utgard-apk.sh' "$T/err" && good "heart: the refusal names the far road" || bad "heart: the refusal names the far road" "$(cat "$T/err")"

# what is not a heavy build passes
expect 0 heart "./gradlew --stop" "heart: gradlew --stop passes (it gives memory back)"
expect 0 heart "./gradlew --version" "heart: gradlew --version passes"
expect 0 heart "grep -rn gradlew android/README.md" "heart: grep for the word passes"
expect 0 heart "cat android/gradlew" "heart: reading the wrapper passes"
expect 0 heart "next dev" "heart: next dev passes"
expect 0 heart "tauri dev" "heart: tauri dev passes"
expect 0 heart "git status" "heart: an ordinary command passes"
expect 0 heart "bin/forge/utgard-apk.sh builder --repo o/r --ref t --app a" "heart: the far APK door passes"
expect 0 heart "python3 - <<'EOF'
s = './gradlew assembleRelease'
EOF
echo done" "heart: a heredoc body is data, not a command"
expect 2 heart "cat >x <<EOF
data
EOF
./gradlew build" "heart: a gradlew after the heredoc ends is still refused"

# a build host: one lane at a time
expect 2 builder "./gradlew assembleRelease" "builder: a bare gradlew is refused (one lane)"
grep -q 'heavy-build-guard.sh run' "$T/err" && good "builder: the refusal gives the wrapped road" || bad "builder: the refusal gives the wrapped road" "$(cat "$T/err")"
expect 0 builder "bin/forge/heavy-build-guard.sh run -- ./gradlew assembleRelease" "builder: under the guard's run it passes"
expect 0 builder "bin/heavy-slot.sh run -- ./gradlew assembleRelease" "builder: under heavy-slot run it passes"

# a machine with no row is never stopped
expect 0 stranger "./gradlew assembleRelease" "no fleet row: allowed (the guard never stops what it cannot judge)"
got="$(YMIR_BUILD_GUARD=off YMIR_THIS_HOST=heart bash "$G" check --command "./gradlew build" >/dev/null 2>&1; echo $?)"
[ "$got" = 0 ] && good "YMIR_BUILD_GUARD=off lets it through" || bad "YMIR_BUILD_GUARD=off lets it through" "got $got"

# run: refuses on the heart, refuses without headroom, runs under the lane otherwise
got="$(YMIR_THIS_HOST=heart bash "$G" run -- true >/dev/null 2>&1; echo $?)"
[ "$got" = 3 ] && good "run on the heart is refused (exit 3)" || bad "run on the heart is refused (exit 3)" "got $got"
got="$(YMIR_THIS_HOST=builder YMIR_MEMINFO="$T/mem.low" bash "$G" run -- true >/dev/null 2>"$T/err"; echo $?)"
if [ "$got" = 3 ] && grep -q 'MiB available' "$T/err"; then good "run without headroom is refused (exit 3)"; else bad "run without headroom is refused" "got $got $(cat "$T/err")"; fi
got="$(YMIR_THIS_HOST=builder YMIR_HEAVY_SLOTS=1 YMIR_HEAVY_SLOT="$T/slot.lock" bash "$G" run --name t -- sh -c 'exit 7' >/dev/null 2>&1; echo $?)"
[ "$got" = 7 ] && good "run on a build host runs the command and passes its exit" || bad "run on a build host passes its exit" "got $got"

# the seam: Claude's PreToolUse adapter carries the refusal
payload='{"tool_name":"Bash","tool_input":{"command":"./gradlew assembleRelease"}}'
got="$(printf '%s' "$payload" | CLAUDE_PROJECT_DIR="$ROOT" YMIR_THIS_HOST=heart bash "$ROOT/bin/gates/checks/claude-pretool.sh" >/dev/null 2>&1; echo $?)"
[ "$got" = 2 ] && good "claude-pretool.sh carries the guard's refusal" || bad "claude-pretool.sh carries the guard's refusal" "got $got"

# the seam: Pi's tool_call extension carries the guard's refusal
pi_out="$(BROKK_ROOT_OVERRIDE="$ROOT" BROKK_STATE_OVERRIDE="$T/pi-state" YMIR_FLEET_REGISTRY="$T/fleet.json" YMIR_MEMINFO="$T/mem.ok" YMIR_THIS_HOST=heart YMIR_BUILD_GUARD=on node --input-type=module - "$ROOT" <<'NODEEOF' 2>&1
import { pathToFileURL } from "node:url";
const root = process.argv[2];
const mod = await import(pathToFileURL(`${root}/.pi/extensions/syn-turnend-guard.ts`).href);
const handlers = {};
mod.default({ on: (name, fn) => { handlers[name] = fn; } });
const out = await handlers.tool_call({ type: "tool_call", toolName: "bash", input: { command: "./gradlew assembleRelease" } });
if (!out.block || !String(out.reason || "").includes("refused")) { console.error(JSON.stringify(out)); process.exit(1); }
NODEEOF
)"
[ "$?" = 0 ] && good "pi extension carries the heavy-build refusal" || bad "pi extension carries the heavy-build refusal" "$pi_out"

# the seam: Codex's PreToolUse hook carries the guard's refusal
codex_cmd="$(python3 - "$ROOT/.codex/hooks.json" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
for h in d["hooks"]["PreToolUse"][0]["hooks"]:
    if "heavy-build-guard.sh" in h.get("command", ""):
        print(h["command"]); break
PYEOF
)"
if [ -n "$codex_cmd" ]; then
  codex_payload='{"tool_name":"Bash","tool_input":{"command":"./gradlew assembleRelease"}}'
  got="$(cd "$ROOT" && printf '%s' "$codex_payload" | YMIR_FLEET_REGISTRY="$T/fleet.json" YMIR_MEMINFO="$T/mem.ok" YMIR_THIS_HOST=heart YMIR_BUILD_GUARD=on bash -lc "$codex_cmd" >/dev/null 2>"$T/err"; echo $?)"
  if [ "$got" = 2 ] && grep -q 'refused' "$T/err"; then good "codex hook carries the heavy-build refusal"; else bad "codex hook carries the heavy-build refusal" "got $got $(cat "$T/err")"; fi
else
  bad "codex hook carries the heavy-build refusal" "no heavy-build hook in .codex/hooks.json"
fi

printf '\n%d ok, %d failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
