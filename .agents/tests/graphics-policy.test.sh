#!/usr/bin/env bash
# graphics-policy.test.sh — the graphics policy is per app (plan 428 phase 3).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_GRAPHICS_STATE_DIR="$T/graphics" YMIR_DESKTOP_ENV="$T/desktop.env"
unset YMIR_DESKTOP_DISABLE_GPU YMIR_DESKTOP_DISABLE_GPU_HLIDSKJALF YMIR_DESKTOP_DISABLE_GPU_SESSRUMNIR
# shellcheck disable=SC1091
. "$ROOT/bin/host/graphics-lib.sh"
fail=0
is() { if [ "$2" = "$3" ]; then printf 'ok   %s\n' "$1"; else printf 'FAIL %s: want %s, got %s\n' "$1" "$2" "$3"; fail=1; fi; }

graphics_hybrid_fragile() { return 0; }   # a fragile hybrid, whatever this machine is
is "the machine answer is unchanged"          software "$(graphics_policy)"
is "an app with no record gets the GPU"       gpu      "$(graphics_policy hlidskjalf)"
is "Sessrumnir keeps its recorded software"   software "$(graphics_policy sessrumnir)"

printf '%s\n' "[1:2/3:FATAL:x.cc(1)] GPU process isn't usable. Goodbye." >"$T/crash.log"
printf '%s\n' "ERROR: Failed to send GetTerminationStatus message to zygote" \
  "FATAL: GPU process isn't usable. Goodbye." >"$T/stopped.log"
graphics_note_last_run hlidskjalf "$T/stopped.log" 2>/dev/null
is "a killed app is not a GPU crash"          gpu      "$(graphics_policy hlidskjalf)"
graphics_note_last_run smidja "$T/crash.log" 2>/dev/null
is "the app that crashed falls back"          software "$(graphics_policy smidja)"
is "and only that app"                        gpu      "$(graphics_policy hlidskjalf)"

is "an app's own 0 beats its record"          gpu      "$(YMIR_DESKTOP_DISABLE_GPU_SMIDJA=0 graphics_policy smidja)"
is "an app's own 1 beats a machine-wide 0"    software "$(YMIR_DESKTOP_DISABLE_GPU=0 YMIR_DESKTOP_DISABLE_GPU_HLIDSKJALF=1 graphics_policy hlidskjalf)"
is "a machine-wide 1 still holds every app"   software "$(YMIR_DESKTOP_DISABLE_GPU=1 graphics_policy hlidskjalf)"

printf 'YMIR_DESKTOP_DISABLE_GPU_HLIDSKJALF=1\n' >"$T/desktop.env"
is "desktop.env names an app's answer"        software "$(desktop_env_load; graphics_policy hlidskjalf)"
is "the environment wins over the file"       gpu      "$(export YMIR_DESKTOP_DISABLE_GPU_HLIDSKJALF=0; desktop_env_load; graphics_policy hlidskjalf)"
exit "$fail"
