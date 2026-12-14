#!/usr/bin/env bash
# test_mic_pick.sh — Ymir records from a mic that is not the Bluetooth headset, and a ward refuses a recorder that
# takes "the default" (plan 353). A fake sound server; every device name is invented.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
PICK="$ROOT/bin/voice/mic-pick.sh"; GUARD="$ROOT/bin/gates/guards/mic-guard.sh"
pass=0; fail=0
t() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home/config" "$T/u"
cat >"$T/bin/pactl" <<'SH'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "list short") for s in $FAKE_SOURCES; do printf '1\t%s\tdriver\tfmt\tIDLE\n' "$s"; done ;;
  "get-default-source ") echo "$FAKE_DEFAULT" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$T/bin/pactl"
export PATH="$T/bin:$PATH" HOME="$T/u" YMIR_HOME="$T/home"; unset YMIR_MIC
pick() { FAKE_SOURCES="$1" FAKE_DEFAULT="$2" bash "$PICK" 2>/dev/null; }

t "the headset is the default: the built-in mic is picked" \
  [ "$(pick 'bluez_input.aa alsa_output.x.monitor alsa_input.builtin' bluez_input.aa)" = alsa_input.builtin ]
t "a default that is not Bluetooth is kept"       [ "$(pick 'alsa_input.one alsa_input.usb' alsa_input.usb)" = alsa_input.usb ]
t "the only mic is the headset: it is used"       [ "$(pick 'bluez_input.aa' bluez_input.aa)" = bluez_input.aa ]
printf 'mic: bluez_input.aa   # his word\n' >"$T/home/config/voice.yaml"
t "the home's choice wins"                        [ "$(pick 'bluez_input.aa alsa_input.builtin' alsa_input.builtin)" = bluez_input.aa ]
printf 'mic: auto\n' >"$T/home/config/voice.yaml"
t "auto means choose"                             [ "$(pick 'bluez_input.aa alsa_input.builtin' bluez_input.aa)" = alsa_input.builtin ]
FAKE_SOURCES='' FAKE_DEFAULT='' bash "$PICK" >/dev/null 2>&1; rc=$?
t "no input at all is a clean skip (3)"           [ "$rc" = 3 ]

# the ward, on a planted tree
P="$T/tree"; mkdir -p "$P/bin/voice" "$P/apps/web/src/services"
printf 'x=$(mic-pick.sh)\npw-record --target "$x" out.wav\n' >"$P/bin/voice/good.sh"
printf 'const s = await navigator.mediaDevices.getUserMedia({ audio: { deviceId } });\n' >"$P/apps/web/src/services/mic.ts"
t "a tree that records through the door passes"   bash "$GUARD" --root "$P"
printf 'arecord -q -d 3 out.wav\n' >"$P/bin/voice/bad.sh"
t "a recorder with no target is refused by file"  bash -c '! o="$(bash "$1" --root "$2" 2>&1)" && grep -q "bin/voice/bad.sh:1" <<<"$o"' _ "$GUARD" "$P"
rm "$P/bin/voice/bad.sh"
printf 'const s = await navigator.mediaDevices.getUserMedia({ audio: true });\n' >"$P/apps/web/src/bad.tsx"
t "a bare getUserMedia is refused and the helper named" bash -c '! o="$(bash "$1" --root "$2" 2>&1)" && grep -q "openMic" <<<"$o"' _ "$GUARD" "$P"
t "this tree passes its own ward"                 bash "$GUARD" --root "$ROOT"
printf 'passed: %d  failed: %d\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
