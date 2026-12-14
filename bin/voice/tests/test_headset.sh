#!/usr/bin/env bash
# test_headset.sh — a headset held in headset mode with no call is named, with who holds its mic, and put back only
# once nothing records (plan 353, phase 3). A fake sound server; every name is invented.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/voice/headset.sh"
pass=0; fail=0
t() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
cat >"$T/bin/pactl" <<'SH'
#!/usr/bin/env bash
case "$*" in
  "list cards") cat "$FAKE/cards" ;;
  "list source-outputs") cat "$FAKE/outputs" ;;
  set-card-profile*) echo "$*" >>"$FAKE/set" ;;
  *) exit 1 ;;
esac
SH
printf '#!/usr/bin/env bash\ncat "$FAKE/call" 2>/dev/null\n' >"$T/bin/in-call"
chmod +x "$T/bin/pactl" "$T/bin/in-call"
export PATH="$T/bin:$PATH" FAKE="$T" YMIR_IN_CALL="$T/bin/in-call"
card() { # <active> <profile>...
  { printf 'Card #1\n\tName: bluez_card.AA\n\tProfiles:\n'; local a="$1"; shift
    for p in "$@"; do printf '\t\t%s: x (sinks: 1)\n' "$p"; done
    printf '\tActive Profile: %s\n' "$a"; } >"$T/cards"
}
: >"$T/outputs"
card a2dp-sink a2dp-sink headset-head-unit
t "a headset in A2DP is healthy"                      bash "$DOOR" check
card headset-head-unit a2dp-sink headset-head-unit
printf 'Source Output #2\n\t\tapplication.name = "example-recorder"\n' >"$T/outputs"
out="$(bash "$DOOR" check)"; rc=$?
t "headset mode with no call is red and names the holder" bash -c '[ "$1" = 1 ] && grep -q "example-recorder" <<<"$2"' _ "$rc" "$out"
bash "$DOOR" fix >/dev/null 2>&1
t "fix does nothing while something records"          [ ! -e "$T/set" ]
: >"$T/outputs"; bash "$DOOR" fix >/dev/null 2>&1
t "fix puts it back once nothing records"             grep -qx 'set-card-profile bluez_card.AA a2dp-sink' "$T/set"
rm -f "$T/set"; echo 'a call' >"$T/call"
t "during a call headset mode is healthy"             bash "$DOOR" check
bash "$DOOR" fix >/dev/null 2>&1
t "and nothing is switched under the call"            [ ! -e "$T/set" ]
rm "$T/call"
card headset-head-unit headset-head-unit off
out="$(bash "$DOOR" check)"; rc=$?
t "a card with no A2DP profile is red and says why"   bash -c '[ "$1" = 1 ] && grep -qi "cache" <<<"$2"' _ "$rc" "$out"
: >"$T/cards"
t "no Bluetooth card at all is healthy"               bash "$DOOR" check
printf 'passed: %d  failed: %d\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
