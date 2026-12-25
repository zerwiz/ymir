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

# the seams: every harness pre-tool seam carries the refusal
payload='{"tool_name":"Bash","tool_input":{"command":"./gradlew assembleRelease"}}'
got="$(printf '%s' "$payload" | CLAUDE_PROJECT_DIR="$ROOT" YMIR_THIS_HOST=heart bash "$ROOT/bin/gates/checks/claude-pretool.sh" >/dev/null 2>&1; echo $?)"
[ "$got" = 2 ] && good "claude-pretool.sh carries the guard's refusal" || bad "claude-pretool.sh carries the guard's refusal" "got $got"

codex_cmd="$(python3 - "$ROOT/.codex/hooks.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(0)
for group in (d.get("hooks") or {}).get("PreToolUse") or []:
    for hook in group.get("hooks") or []:
        command = hook.get("command", "")
        if isinstance(command, str) and "heavy-build-guard.sh" in command:
            print(command)
            raise SystemExit
PY
)"
if [ -n "$codex_cmd" ]; then
    good ".codex/hooks.json registers the heavy-build guard in PreToolUse"
    got="$(printf '%s' "$payload" | (cd "$ROOT" && YMIR_THIS_HOST=heart bash -c "$codex_cmd") >/dev/null 2>"$T/err"; echo $?)"
    [ "$got" = 2 ] && good "the codex hook carries the guard's refusal" || bad "the codex hook carries the guard's refusal" "got $got $(cat "$T/err")"
else
    bad ".codex/hooks.json registers the heavy-build guard in PreToolUse"
fi

# Pi's tool_call seam: load the extension and ask it to block a Gradle build
pi_ext="$ROOT/.pi/extensions/syn-turnend-guard.ts"
if [ ! -f "$pi_ext" ] && git -C "$ROOT" sparse-checkout list 2>/dev/null | grep -qxF '!/.pi/extensions/'; then
    mkdir -p "$T/sparse"
    git -C "$ROOT" archive HEAD .pi/extensions | tar -x -C "$T/sparse"
    pi_ext="$T/sparse/.pi/extensions/syn-turnend-guard.ts"
fi
if command -v node >/dev/null 2>&1 && [ -f "$pi_ext" ]; then
    mkdir -p "$T/pistate"
    got="$(BROKK_ROOT_OVERRIDE="$ROOT" BROKK_STATE_OVERRIDE="$T/pistate" YMIR_THIS_HOST=heart node --no-warnings --input-type=module -e '
const ext = (await import(process.argv[1])).default;
const handlers = {};
ext({ on(name, fn) { handlers[name] = fn; }, sendMessage() {}, sendUserMessage() {} });
const res = await handlers.tool_call({ type: "tool_call", toolName: "bash", input: { command: "./gradlew assembleRelease" } });
if (!res || res.block !== true || !String(res.reason || "").includes("utgard-apk.sh")) process.exit(1);
' "$pi_ext" >/dev/null 2>"$T/pi.err"; echo $?)"
    [ "$got" = 0 ] && good "Pi's tool_call seam carries the guard's refusal" || bad "Pi's tool_call seam carries the guard's refusal" "$(cat "$T/pi.err")"
else
    bad "Pi's tool_call seam carries the guard's refusal" "node or $pi_ext missing"
fi

grep -q 'bin/forge/heavy-build-guard.sh' "$ROOT/.agents/harness/opencode/plugins/syn-pretool-check.js" \
    && good "OpenCode's pre-tool plugin lists the heavy-build guard" \
    || bad "OpenCode's pre-tool plugin lists the heavy-build guard"

for seam in .agents/harnesses/claude-worker.settings.json .agents/harnesses/claude-judge.settings.json .cursor/hooks.json; do
    if grep -q 'heavy-build-guard.sh' "$ROOT/$seam"; then
        good "$seam carries the heavy-build guard"
    else
        bad "$seam carries the heavy-build guard"
    fi
done

got="$(printf '%s' '{"tool_input":{"command":"./gradlew assembleRelease"}}' | YMIR_THIS_HOST=heart bash "$G" hook >/dev/null 2>&1; echo $?)"
[ "$got" = 2 ] && good "heavy-build-guard.sh hook reads the JSON payload and refuses" || bad "heavy-build-guard.sh hook reads the JSON payload and refuses" "got $got"
got="$(printf '%s' '{"command":"./gradlew assembleRelease"}' | YMIR_THIS_HOST=heart bash "$G" hook >/dev/null 2>&1; echo $?)"
[ "$got" = 2 ] && good "heavy-build-guard.sh hook reads a bare top-level command and refuses" || bad "heavy-build-guard.sh hook reads a bare top-level command and refuses" "got $got"

printf '\n%d ok, %d failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
