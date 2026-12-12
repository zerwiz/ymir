#!/usr/bin/env bash
# test_runtime_deploy_arm_first.sh — bin/engine/runtime-deploy.sh restarts the arm first and judges by polling:
#   a. a unit that is still `activating` for 10 s after its restart settles, and the move is not rolled back;
#   b. the arm units restart first, the arm is waited on (`rodd-arm.sh who`), and only then the other units restart;
#   c. a unit that really fails is still FAIL and still rolls back, and the rollback restarts the arm first too.
# Everything runs in a temp HOME with a stand-in systemctl first on PATH and a stand-in arm door in the pin.
# No real unit, lease or pin is touched.
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DEPLOY="$REPO/bin/engine/runtime-deploy.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }

# the stand-in systemctl: every call is logged. A restart stamps the unit's start time; `show` answers by unit:
#   FAKE_SLOW="<unit>:<seconds>"  activating/start until that many seconds after its restart, then active/running
#   FAKE_BROKEN="<unit>"          failed/failed with Result=exit-code
#   every other unit              active/running
mkdir -p "$T/bin" "$T/home/config" "$T/started"
cat > "$T/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_LOG"
unit="${!#}"; base="${unit%.service}"
case "$*" in
  *list-unit-files*) printf 'unit.service enabled enabled\n' ;;
  *restart*) date +%s > "$FAKE_STARTED/$base" ;;
  *"-p ActiveState -p SubState"*)
    if [ "$base" = "${FAKE_BROKEN:-}" ]; then printf 'failed\nfailed\n'
    elif [ "$base" = "${FAKE_SLOW%%:*}" ]; then
      t0=$(cat "$FAKE_STARTED/$base" 2>/dev/null || date +%s)
      if [ $(( $(date +%s) - t0 )) -lt "${FAKE_SLOW#*:}" ]; then printf 'activating\nstart\n'; else printf 'active\nrunning\n'; fi
    else printf 'active\nrunning\n'; fi ;;
  *"-p Result"*) [ "$base" = "${FAKE_BROKEN:-}" ] && printf 'exit-code\n' || printf 'success\n' ;;
  *"-p Type"*) printf 'simple\n' ;;
esac
exit 0
EOF
chmod +x "$T/bin/systemctl"
export FAKE_LOG="$T/systemctl.log" FAKE_STARTED="$T/started" FAKE_WHO="$T/who.count"

# an origin with two commits, and a pin cloned from it standing on the first. The pin carries a stand-in arm door:
# `who` is logged, and the arm counts as held from its FAKE_ARM_AFTER-th ask.
git init -q "$T/origin"
mkdir -p "$T/origin/bin/engine" "$T/origin/bin/voice"
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/origin/bin/engine/units.sh"; chmod +x "$T/origin/bin/engine/units.sh"
cat > "$T/origin/bin/voice/rodd-arm.sh" <<'EOF'
#!/usr/bin/env bash
printf 'arm %s\n' "$*" >> "$FAKE_LOG"
n=$(( $(cat "$FAKE_WHO" 2>/dev/null || echo 0) + 1 )); printf '%s' "$n" > "$FAKE_WHO"
[ "$n" -ge "${FAKE_ARM_AFTER:-2}" ] && exit 0 || exit 3
EOF
chmod +x "$T/origin/bin/voice/rodd-arm.sh"
printf 'one\n' > "$T/origin/app.txt"
git -C "$T/origin" add -A && git -C "$T/origin" -c user.email=t@t -c user.name=t commit -qm one
first=$(git -C "$T/origin" rev-parse HEAD)
git clone -q "$T/origin" "$T/pin"
printf 'two\n' > "$T/origin/app.txt"
git -C "$T/origin" -c user.email=t@t -c user.name=t commit -qam two
second=$(git -C "$T/origin" rev-parse HEAD)
br=$(git -C "$T/origin" symbolic-ref --short HEAD)

run() {  # <units> — from a clean pin on the first commit, with a fresh log and arm counter
  git -C "$T/pin" reset -q --hard "$first"; : > "$FAKE_LOG"; rm -f "$FAKE_WHO" "$T/started/"*
  HOME="$T/home" YMIR_HOME="$T/home" PATH="$T/bin:$PATH" YMIR_RUNTIME_DIR="$T/pin" YMIR_RUNTIME_BRANCH="$br" \
    YMIR_RUNTIME_UNITS="$1" YMIR_RUNTIME_ARM_WAIT=20 YMIR_RUNTIME_POLL_SECONDS=1 bash "$DEPLOY" 2>&1; }
line_of() { grep -n -F -x -- "$1" "$2" | head -1 | cut -d: -f1; }

# a · a unit that settles at 10 s is not a FAIL (the old single look at 6 s rolled this move back)
out=$(FAKE_SLOW=slow:10 run "slow"); rc=$?
[ "$rc" = 0 ] && ok "a unit that settles at 10 s: the move stands (exit 0)" || bad "slow unit: rc=$rc out=$out"
[ "$(git -C "$T/pin" rev-parse HEAD)" = "$second" ] && ok "the pin stands on the new commit" || bad "the pin was rolled back"
printf '%s' "$out" | grep -Eq '^slow +simple +active/running +ok' && ok "the table judges it active/running ok" || bad "table: $out"

# b · the arm units restart first, the arm is waited on, then the rest (listed before the arm on purpose)
out=$(FAKE_ARM_AFTER=2 run "fake ymir-syn-watch"); rc=$?
[ "$rc" = 0 ] && ok "arm-first move exits 0" || bad "arm-first: rc=$rc out=$out"
r_arm=$(line_of "--user restart ymir-syn-watch.service" "$FAKE_LOG")
r_fake=$(line_of "--user restart fake.service" "$FAKE_LOG")
held=$(grep -n -F -x 'arm who' "$FAKE_LOG" | sed -n 2p | cut -d: -f1)
[ -n "$r_arm" ] && [ -n "$r_fake" ] && [ "$r_arm" -lt "$r_fake" ] && ok "the arm unit restarts before the others" \
  || bad "restart order: arm=$r_arm fake=$r_fake"
[ -n "$held" ] && [ -n "$r_arm" ] && [ -n "$r_fake" ] && [ "$r_arm" -lt "$held" ] && [ "$held" -lt "$r_fake" ] \
  && ok "the arm is asked until held, between the arm's restart and the rest" || bad "arm wait: arm=$r_arm held=$held fake=$r_fake"

# c · a unit that really fails is still FAIL and still rolls back, and the rollback restarts the arm first
out=$(FAKE_BROKEN=broken FAKE_ARM_AFTER=1 run "broken ymir-syn-watch"); rc=$?
[ "$rc" = 4 ] && ok "a failed unit still rolls the move back (exit 4)" || bad "broken: rc=$rc out=$out"
printf '%s' "$out" | grep -Eq '^broken +simple +failed/failed +FAIL' && ok "the table names it FAIL" || bad "table: $out"
[ "$(git -C "$T/pin" rev-parse HEAD)" = "$first" ] && ok "the pin stands on the last good commit again" || bad "pin not rolled back"
rb=$(grep -n -F -x -- '--user daemon-reload' "$FAKE_LOG" | tail -1 | cut -d: -f1)
tail -n +"${rb:-1}" "$FAKE_LOG" > "$T/rollback.log"
r_arm=$(line_of "--user restart ymir-syn-watch.service" "$T/rollback.log")
r_bad=$(line_of "--user restart broken.service" "$T/rollback.log")
[ -n "$r_arm" ] && [ -n "$r_bad" ] && [ "$r_arm" -lt "$r_bad" ] && ok "the rollback restarts the arm unit first too" \
  || bad "rollback order: arm=$r_arm broken=$r_bad"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
