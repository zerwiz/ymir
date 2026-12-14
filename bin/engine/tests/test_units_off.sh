#!/usr/bin/env bash
# test_units_off.sh — a unit that is turned off, or retired, leaves nothing `failed` behind (2026-12-14).
#   1. a door this machine does not name: its kept files are re-rendered and its failed state is cleared
#   2. a `mode: retired` entry is turned off and its failed state cleared; `check` asks nothing of it
#   3. review-seat's own clone is not read as a unit off the pin
# Temp HOME, a fake unit dir and a fake systemctl: no real unit is read, written or stopped.
set -uo pipefail
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
pass=0; fail=0
t() { local name=$1; shift; if "$@"; then printf '  ok   %s\n' "$name"; pass=$((pass+1)); else printf '  FAIL %s\n' "$name"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_DATA_HOME="$T/home/.local/share"   # allow-home-default: the test fences HOME in a temp dir
export YMIR_HOME="$T/ymirhome" YMIR_STATE_DIR="$T/state" YMIR_RUNTIME_DIR="$T/pin"
export YMIR_UNIT_DIR="$T/units" YMIR_APPLICATIONS_DIR="$T/apps-dir" YMIR_AUTOSTART_DIR="$T/autostart"
export YMIR_UNITS_NO_ROLE_PROBE=1 YMIR_UNITS_ALLOW_NO_PIN=1
unset YMIR_ROLE YMIR_UNITS_ROLES 2>/dev/null || true
MACHINE="$(hostname -s | tr 'A-Z' 'a-z')"
mkdir -p "$HOME" "$YMIR_HOME/config/machines/$MACHINE" "$YMIR_UNIT_DIR" "$T/pin/.git" "$T/bin"
printf 'issue-watch:\n  enabled: off\n' >"$YMIR_HOME/config/machines/$MACHINE/wardens.yaml"
cat >"$T/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STUB_LOG"
case "$*" in *is-failed*) echo failed ;; *is-active*) echo inactive ;; *is-enabled*) echo disabled ;; esac
STUB
chmod +x "$T/bin/systemctl"
export STUB_LOG="$T/calls" PATH="$T/bin:$PATH"
UNITS="$ROOT/bin/engine/units.sh"

# 1
printf '[Service]\nExecStart=/usr/bin/env bash %s/bin/forge/issue-watch.sh\n' "$T/pin" >"$YMIR_UNIT_DIR/issue-watch.service"
printf '[Timer]\nOnBootSec=1min\n' >"$YMIR_UNIT_DIR/issue-watch.timer"
out="$(bash "$UNITS" write issue-watch 2>&1)"
t "off door: the kept unit is re-rendered" grep -q 'SuccessExitStatus=78' "$YMIR_UNIT_DIR/issue-watch.service"
t "off door: its failed state is cleared" grep -q -- '--user reset-failed issue-watch.service' "$STUB_LOG"
t "off door: nothing is enabled or started" bash -c '! grep -qE -- "--user (enable|start)" "$0"' "$STUB_LOG"

# 2
: >"$STUB_LOG"
printf '[Service]\nExecStart=/usr/bin/bash %s/bin/gimle/project-and-publish.sh\n' "$T/pin" >"$YMIR_UNIT_DIR/gimle-project.service"
out="$(bash "$UNITS" write gimle-project 2>&1)"
t "retired: reported as turned off" grep -q 'retired' <<<"$out"
t "retired: its failed state is cleared" grep -q -- '--user reset-failed gimle-project.service' "$STUB_LOG"
t "retired: the file is kept" [ -f "$YMIR_UNIT_DIR/gimle-project.service" ]

# 3: a clone that is a Ymir tree
mkdir -p "$T/clone/RULES" "$T/clone/bin/engine"; touch "$T/clone/bin/engine/ymir-install.sh"
printf '[Service]\nWorkingDirectory=%s\nExecStart=/usr/bin/env bash %s/bin/forge/review-seat.sh ensure --clone %s\n' \
  "$T/clone" "$T/pin" "$T/clone" >"$YMIR_UNIT_DIR/review-seat.service"
out="$(bash "$UNITS" check 2>&1)"
t "review-seat: its own clone is not off the pin" bash -c '! grep -q "review-seat.*OFF-PIN" <<<"$0"' "$out"
t "retired: check asks nothing of it" bash -c '! grep -q "gimle-project" <<<"$0"' "$out"

printf 'test_units_off: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
