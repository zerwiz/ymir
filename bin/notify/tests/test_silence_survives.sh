#!/usr/bin/env bash
# test_silence_survives.sh — a silence is never lost to another writer of state/notify/state.json (P-0069: 15 tunnel
# silences read silenced:0 the next morning). The file was read and rewritten with no lock. Usage: no arguments.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/state/notify" "$T/shim"
printf '#!/bin/sh\nexit 0\n' >"$T/shim/notify-send"; cp "$T/shim/notify-send" "$T/shim/omarchy-notification-send"; chmod +x "$T/shim/"*
# a large state widens the window between a read and its write, as a week of seen keys does
python3 -c 'import json,sys,time; json.dump({"seen":{"k%d"%i:time.time() for i in range(60000)}}, open(sys.argv[1],"w"))' "$T/home/state/notify/state.json"
for i in $(seq 1 20); do
  env -u BROKK_STATE_OVERRIDE -u YMIR_STATE_DIR PATH="$T/shim:$PATH" HOME="$T" YMIR_HOME="$T/home" \
    timeout 120 bash "$ROOT/bin/notify/send.sh" --silence "g$i" >/dev/null 2>&1 &
done
wait
n="$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1])).get("silenced",{})))' "$T/home/state/notify/state.json" 2>/dev/null || echo unreadable)"
if [ "$n" = 20 ]; then echo "test_silence_survives: PASS (20 of 20)"; else echo "test_silence_survives: FAIL ($n of 20 silences kept)"; exit 1; fi
