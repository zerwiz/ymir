#!/usr/bin/env bash
# test_screen_suite.sh — the desktop suite across Omarchy (Hyprland), Ubuntu GNOME Wayland and X11
# (plan 455), proved with recording stand-ins and NO live display.
#
# What is checked, and why:
#   session-env   the seat's own session env is resolved (wayland socket, dbus, display), and no session is a refusal
#   wl-input      ydotool is invoked for type/paste/key/click/scroll; absent, the door refuses naming the package
#   gnome         doctor names each capability; shot/notify/open/monitors really call gdbus/xdg-open;
#                 list/focus/workspaces refuse BY NAME (GNOME Wayland has no client window API);
#                 no ydotool -> input refuses naming ydotool
#   x11           list/find/focus/shot/type/paste/key/click/notify/workspaces call xdotool/xclip/maim/
#                 notify-send/wmctrl; missing xdotool is a refusal naming the package
#   screen.sh     the backend is probed/overridable; windows==list; every backend is routed; none refuses (exit 3);
#                 hyprland shot needs grim and calls it; hyprland doctor names the dialect
#   help          every new entry script answers --help and exits 0
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
D="$REPO/bin/desktop"
FX="$D/tests/fixtures/hypr"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# ── recording stand-ins ───────────────────────────────────────────────────────────────────────────────
SB="$T/bin"; mkdir -p "$SB"
mkdir -p "$T/rt"
python3 - "$T/rt/wayland-0" <<'PY'
import socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])
PY

cat >"$SB/gdbus" <<'EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"$LOG/gdbus.log"
case "$*" in
  *Screenshot.Screenshot*)
    f="${@: -1}"; printf 'x' > "$f"; printf "(true, '%s')\n" "$f" ;;
  *NameHasOwner*) printf '(true,)\n' ;;
  *Notify*) printf '(uint32 7,)\n' ;;
  *GetCurrentState*) printf "((uint32 1, [('eDP-1',)], [], {}))\n" ;;
esac
exit 0
EOF
cat >"$SB/xdg-open" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG/xdg-open.log"
exit 0
EOF
cat >"$SB/ydotool" <<'EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"$LOG/ydotool.log"
exit 0
EOF
cat >"$SB/wl-copy" <<'EOF'
#!/usr/bin/env bash
cat > "$LOG/wl-copy.log"
exit 0
EOF
cat >"$SB/notify-send" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG/notify-send.log"
exit 0
EOF
cat >"$SB/xdotool" <<'EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"$LOG/xdotool.log"
case "${1:-}" in
  search)
    case "$*" in *--pid*) [ "${FAKE_FIND:-1}" = 0 ] && exit 1; echo 202 ;; *) [ "${FAKE_FIND:-1}" = 0 ] && exit 1; printf '101\n102\n' ;; esac ;;
  getwindowname) printf 'window %s\n' "${2:-}" ;;
  getactivewindow) printf '101\n' ;;
  windowactivate) exit 0 ;;
esac
exit 0
EOF
cat >"$SB/xclip" <<'EOF'
#!/usr/bin/env bash
cat > "$LOG/xclip.log"
exit 0
EOF
cat >"$SB/wmctrl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOG/wmctrl.log"
case "${1:-}" in
  -d) printf '0  * DG: 1920x1080  VP: 0,0  WA: 0,0 1920x1080  Work\n1  - DG: 1920x1080  VP: 0,0  WA: 0,0 1920x1080  Play\n' ;;
esac
exit 0
EOF
cat >"$SB/maim" <<'EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"$LOG/maim.log"
printf 'x' > "${@: -1}"
exit 0
EOF
cat >"$SB/grim" <<'EOF'
#!/usr/bin/env bash
(IFS='|'; printf '%s\n' "$*") >>"$LOG/grim.log"
printf 'x' > "${@: -1}"
exit 0
EOF
cat >"$SB/xrandr" <<'EOF'
#!/usr/bin/env bash
printf 'eDP-1 connected primary 1920x1080+0+0\nHDMI-A-1 disconnected\n'
EOF
chmod +x "$SB"/*
export PATH="$SB:$PATH"
export LOG="$T/log"
mkdir -p "$LOG"

# A GNOME Wayland session's env, as session-env.sh resolves it
export XDG_RUNTIME_DIR="$T/rt" WAYLAND_DISPLAY="wayland-0" XDG_SESSION_TYPE="wayland" \
       DBUS_SESSION_BUS_ADDRESS="unix:path=$T/rt/bus"
unset DISPLAY XAUTHORITY

# ── help ──────────────────────────────────────────────────────────────────────────────────────────────
for s in session-env.sh wl-input.sh gnome.sh x11.sh screen.sh; do
  out="$(bash "$D/$s" --help 2>&1)"; rc=$?
  check "help: $s answers --help (exit 0)" '[ $rc = 0 ] && [ -n "$out" ]'
done

# ── session-env ───────────────────────────────────────────────────────────────────────────────────────
out="$(bash "$D/session-env.sh" show)"
check "session-env: resolves the wayland session" '[[ "$out" == *"\"wayland\""* && "$out" == *"wayland-0"* ]]'
out="$(bash "$D/session-env.sh" get WAYLAND_DISPLAY)"
check "session-env: get returns the wayland socket name" '[ "$out" = wayland-0 ]'
out="$(env -u XDG_RUNTIME_DIR -u WAYLAND_DISPLAY -u DISPLAY -u XDG_SESSION_TYPE -u DBUS_SESSION_BUS_ADDRESS bash "$D/session-env.sh" show 2>&1)"; rc=$?
check "session-env: no session refuses (exit 3)" '[ $rc = 3 ]'

# ── wl-input ──────────────────────────────────────────────────────────────────────────────────────────
bash "$D/wl-input.sh" type "hello" >/dev/null; rc=$?
check "wl-input: type calls ydotool type" '[ $rc = 0 ] && grep -qF "type|--delay|12|--|hello" "$LOG/ydotool.log"'
bash "$D/wl-input.sh" paste "paste me" >/dev/null
check "wl-input: paste copies then sends ctrl+v" 'grep -qF "paste me" "$LOG/wl-copy.log" && grep -qF "key|ctrl+v" "$LOG/ydotool.log"'
bash "$D/wl-input.sh" key ctrl+shift+t >/dev/null
check "wl-input: key passes the chord" 'grep -qF "key|ctrl+shift+t" "$LOG/ydotool.log"'
bash "$D/wl-input.sh" click 400 300 --right --double >/dev/null
check "wl-input: click moves absolutely and clicks right twice" 'grep -qF "mousemove|--absolute|400|300" "$LOG/ydotool.log" && grep -qF "click|--repeat|2|0xC1" "$LOG/ydotool.log"'
bash "$D/wl-input.sh" scroll -2 >/dev/null
check "wl-input: scroll down clicks button 5 twice" '[ "$(grep -cF "click|5" "$LOG/ydotool.log")" = 2 ]'
out="$(YMIR_YDOTOOL=/nonexistent/ydotool bash "$D/wl-input.sh" type x 2>&1)"; rc=$?
check "wl-input: no ydotool refuses naming ydotool (exit 3)" '[ $rc = 3 ] && [[ "$out" == *ydotool* ]]'

# ── gnome ─────────────────────────────────────────────────────────────────────────────────────────────
out="$(bash "$D/gnome.sh" doctor)"; rc=$?
check "gnome: doctor exit 0 and names session/shot/open/input" '[ $rc = 0 ] && [[ "$out" == *gnome-doctor* && "$out" == *"\"session\",\"ok\""* && "$out" == *"\"input\",\"ok\""* ]]'
out="$(bash "$D/gnome.sh" shot --out "$T/shot.png")"; rc=$?
check "gnome: shot calls org.gnome.Shell.Screenshot and writes the file" '[ $rc = 0 ] && [ -s "$T/shot.png" ] && grep -qF "org.gnome.Shell.Screenshot" "$LOG/gdbus.log"'
err="$(bash "$D/gnome.sh" shot --out "$T/x.png" --window 5 2>&1 >/dev/null)"; rc=$?
check "gnome: a window shot refuses (exit 3)" '[ $rc = 3 ]'
out="$(bash "$D/gnome.sh" notify "hello there")"; rc=$?
check "gnome: notify calls org.freedesktop.Notifications" '[ $rc = 0 ] && grep -qF "org.freedesktop.Notifications" "$LOG/gdbus.log"'
out="$(bash "$D/gnome.sh" monitors)"; rc=$?
check "gnome: monitors calls Mutter DisplayConfig" '[ $rc = 0 ] && grep -qF "DisplayConfig.GetCurrentState" "$LOG/gdbus.log"'
bash "$D/gnome.sh" open "$T/shot.png" >/dev/null; sleep 0.3
check "gnome: open calls xdg-open with the target" 'grep -qF "$T/shot.png" "$LOG/xdg-open.log"'
for v in list windows find active focus workspaces; do
  err="$(bash "$D/gnome.sh" $v 2>&1 >/dev/null)"; rc=$?
  check "gnome: $v refuses by name on Wayland (exit 3)" '[ $rc = 3 ] && [[ "$err" == *Wayland* ]]'
done
err="$(YMIR_YDOTOOL=/nonexistent/ydotool bash "$D/gnome.sh" type hi 2>&1 >/dev/null)"; rc=$?
check "gnome: type without ydotool refuses naming ydotool (exit 3)" '[ $rc = 3 ] && [[ "$err" == *ydotool* ]]'
bash "$D/gnome.sh" type hi >/dev/null; rc=$?
check "gnome: type with ydotool lands (exit 0)" '[ $rc = 0 ] && grep -qF "type|--delay|12|--|hi" "$LOG/ydotool.log"'
err="$(env -u WAYLAND_DISPLAY -u XDG_SESSION_TYPE -u DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR="$T/empty" bash "$D/gnome.sh" shot --out "$T/y.png" 2>&1 >/dev/null)"; rc=$?
check "gnome: no session refuses (exit 3)" '[ $rc = 3 ]'

# ── x11 ───────────────────────────────────────────────────────────────────────────────────────────────
X() { DISPLAY=:99 bash "$D/x11.sh" "$@"; }
out="$(X doctor)"; rc=$?
check "x11: doctor exit 0 and names capabilities" '[ $rc = 0 ] && [[ "$out" == *x11-doctor* && "$out" == *"\"display\",\"ok\""* ]]'
out="$(X list)"; rc=$?
check "x11: list prints the two windows" '[ $rc = 0 ] && [[ "$out" == "x11-windows[2]"* && "$out" == *"\"101\",\"window 101\""* ]]'
out="$(X list --json)"; rc=$?
check "x11: list --json is JSON" '[ $rc = 0 ] && printf "%s" "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); assert len(d)==2"'
out="$(X find firefox)"; rc=$?
check "x11: find asks xdotool search --name" '[ $rc = 0 ] && grep -qF "search|--name|firefox" "$LOG/xdotool.log"'
out="$(FAKE_FIND=0 X find nope 2>/dev/null)"; rc=$?
check "x11: find with no match is exit 4" '[ $rc = 4 ]'
out="$(X active)"; rc=$?
check "x11: active is the focused id" '[ $rc = 0 ] && [ "$out" = 101 ]'
out="$(YMIR_X11_STATE="$T/x11-back" X focus 102)"; rc=$?
check "x11: focus activates and remembers what had focus" '[ $rc = 0 ] && [ "$(cat "$T/x11-back")" = 101 ] && grep -qF "windowactivate|--sync|102" "$LOG/xdotool.log"'
out="$(YMIR_X11_STATE="$T/x11-back" X back)"; rc=$?
check "x11: back returns focus to 101" '[ $rc = 0 ] && grep -qF "windowactivate|--sync|101" "$LOG/xdotool.log"'
X shot --out "$T/x11shot.png" >/dev/null; rc=$?
check "x11: shot calls maim and writes the file" '[ $rc = 0 ] && [ -s "$T/x11shot.png" ] && grep -qF -- "-x|$T/x11shot.png" "$LOG/maim.log"'
X type "hello" >/dev/null
check "x11: type calls xdotool type" 'grep -qF "type|--delay|12|--|hello" "$LOG/xdotool.log"'
X paste "clip" >/dev/null
check "x11: paste copies with xclip then ctrl+v" 'grep -qF "clip" "$LOG/xclip.log" && grep -qF "key|--clearmodifiers|ctrl+v" "$LOG/xdotool.log"'
X key alt+Tab >/dev/null
check "x11: key calls xdotool key" 'grep -qF "key|--clearmodifiers|alt+Tab" "$LOG/xdotool.log"'
X click 10 20 --right >/dev/null
check "x11: click moves and clicks button 3" 'grep -qF "mousemove|--sync|10|20" "$LOG/xdotool.log" && grep -qF "click|3" "$LOG/xdotool.log"'
X scroll 2 >/dev/null
check "x11: scroll up clicks button 4 twice" '[ "$(grep -cF "click|4" "$LOG/xdotool.log")" = 2 ]'
X notify "hi there" >/dev/null
check "x11: notify calls notify-send" 'grep -qF "hi there" "$LOG/notify-send.log"'
out="$(X workspaces)"; rc=$?
check "x11: workspaces lists wmctrl desktops" '[ $rc = 0 ] && [[ "$out" == "x11-workspaces[2]"* && "$out" == *"Work"* ]]'
X workspace 1 >/dev/null
check "x11: workspace switches with wmctrl -s" 'grep -qF -- "-s 1" "$LOG/wmctrl.log"'
out="$(X monitors)"; rc=$?
check "x11: monitors parses xrandr connected outputs" '[ $rc = 0 ] && [[ "$out" == *"eDP-1"*"1920x1080"* ]]'
# no DISPLAY: refused
err="$(env -u DISPLAY bash "$D/x11.sh" list 2>&1 >/dev/null)"; rc=$?
check "x11: no DISPLAY refuses (exit 3)" '[ $rc = 3 ] && [[ "$err" == *DISPLAY* ]]'
# a missing tool is named, never a silent no-op
UNB="$T/unbin"; mkdir -p "$UNB"
for t in bash sed tr wc cat head dirname printf; do p="$(command -v $t)" && ln -sf "$p" "$UNB/$t"; done
err="$(env -u YMIR_YDOTOOL PATH="$UNB" DISPLAY=:99 bash "$D/x11.sh" list 2>&1 >/dev/null)"; rc=$?
check "x11: missing xdotool refuses naming xdotool (exit 3)" '[ $rc = 3 ] && [[ "$err" == *xdotool* ]]'

# ── screen.sh ─────────────────────────────────────────────────────────────────────────────────────────
out="$(YMIR_SCREEN_BACKEND=gnome bash "$D/screen.sh" backend)"; check "screen: backend override answers gnome" '[ "$out" = gnome ]'
out="$(YMIR_SCREEN_BACKEND=gnome bash "$D/screen.sh" doctor)"; rc=$?
check "screen: gnome doctor is routed to gnome.sh" '[ $rc = 0 ] && [[ "$out" == *gnome-doctor* ]]'
err="$(YMIR_SCREEN_BACKEND=gnome bash "$D/screen.sh" list 2>&1 >/dev/null)"; rc=$?
check "screen: gnome list refuses by name" '[ $rc = 3 ] && [[ "$err" == *Wayland* ]]'
err="$(YMIR_SCREEN_BACKEND=gnome bash "$D/screen.sh" windows 2>&1 >/dev/null)"; rc=$?
check "screen: windows is routed as list on gnome" '[ $rc = 3 ]'
out="$(YMIR_SCREEN_BACKEND=gnome bash "$D/screen.sh" shot --out "$T/shs.png")"; rc=$?
check "screen: gnome shot lands through the door" '[ $rc = 0 ] && [ -s "$T/shs.png" ]'
out="$(YMIR_SCREEN_BACKEND=x11 DISPLAY=:99 bash "$D/screen.sh" list)"; rc=$?
check "screen: x11 list is routed" '[ $rc = 0 ] && [[ "$out" == "x11-windows[2]"* ]]'
err="$(YMIR_SCREEN_BACKEND=none bash "$D/screen.sh" list 2>&1 >/dev/null)"; rc=$?
check "screen: no backend refuses (exit 3) and names what it looked for" '[ $rc = 3 ] && [[ "$err" == *Hyprland* && "$err" == *GNOME* && "$err" == *X11* ]]'
err="$(YMIR_SCREEN_BACKEND=gnome bash "$D/screen.sh" nonsense 2>&1 >/dev/null)"; rc=$?
check "screen: unknown verb is usage (exit 2)" '[ $rc = 2 ]'

# hyprland routing, with the recorded fake hyprctl
S="$T/hypr"; mkdir -p "$S"
export HYPR_FAKE_DIALECT=classic HYPR_FAKE_DIR="$FX" HYPR_FAKE_STATE="$S/fake"
export YMIR_HYPRCTL="$FX/fake-hyprctl" YMIR_HYPR_PROC="$FX/proc" YMIR_HYPR_STATE="$S/back" YMIR_HYPR_SETTLE=0.2
unset HYPR_FAKE_NOFOCUS HYPR_FAKE_CONFIGERRORS YMIR_HYPR_FIRST
out="$(YMIR_SCREEN_BACKEND=hyprland bash "$D/screen.sh" windows)"; rc=$?
check "screen: hyprland windows routes to hypr.sh windows" '[ $rc = 0 ] && [[ "$out" == "hypr-windows["* ]]'
out="$(YMIR_SCREEN_BACKEND=hyprland bash "$D/screen.sh" doctor)"; rc=$?
check "screen: hyprland doctor names the dialect" '[ $rc = 0 ] && [[ "$out" == *"\"hyprland\""* && "$out" == *"\"classic\""* ]]'
out="$(YMIR_SCREEN_BACKEND=hyprland bash "$D/screen.sh" shot --out "$T/hyb.png")"; rc=$?
check "screen: hyprland shot calls grim" '[ $rc = 0 ] && [ -s "$T/hyb.png" ] && grep -qF "$T/hyb.png" "$LOG/grim.log"'
err="$(YMIR_SCREEN_BACKEND=hyprland bash "$D/screen.sh" shot --out "$T/hyb2.png" --window foot 2>&1 >/dev/null)"; rc=$?
check "screen: a window shot on hyprland refuses (exit 3)" '[ $rc = 3 ]'

printf 'test_screen_suite: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
