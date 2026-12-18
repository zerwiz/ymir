#!/usr/bin/env bash
# test_toast_plain_and_portable.sh — a toast is readable, clickable, and shows on every desktop (2026-12-18).
#
# Proves, with shims only (no toast ever reaches a desktop):
#   1. the Omarchy road gets the app name as --app-name, and the headline is the title, never "-a"
#   2. a title is cleaned: no leading dash, no [host · tool/CRITICAL] tag, no pid, no long hex id
#   3. macOS (osascript) and Windows/WSL (powershell) each get the text through the environment
#   4. a problem-source line with no target opens the Hlidskjalf page that shows the problem
#
#   bash bin/notify/tests/test_toast_plain_and_portable.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
DOOR="$ROOT/bin/notify/open-target.sh"
FAILED=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s%s\n' "$1" "${2:+ — $2}"; FAILED=1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
SHIM="$TMP/shim"; mkdir -p "$SHIM" "$TMP/home/state"; printf 'x' >"$TMP/doc.md"   # a target that exists on any seat, gate or no gate

# 1 + 2: the real door, a shim for the Omarchy sender that records its words one per line
printf '#!/bin/sh\nfor a in "$@"; do printf "%%s\\n" "$a"; done >"%s/omarchy.args"\n' "$TMP" >"$SHIM/omarchy-notification-send"
chmod +x "$SHIM/omarchy-notification-send"
run_toast() {
  PATH="$SHIM:$PATH" YMIR_HOME="$TMP/home" YMIR_NOTIFY_ALLOW_TOAST=1 YMIR_NOTIFY_VAULT=0 YMIR_NOTIFY_OWNER_ROAD=0 \
    bash "$DOOR" toast --title "$1" --target "file:$TMP/doc.md" >/dev/null 2>&1
}
run_toast "Review ready"
args="$(cat "$TMP/omarchy.args" 2>/dev/null)"
if printf '%s\n' "$args" | grep -qx -- '--app-name'; then pass "the app name travels as --app-name"; else fail "no --app-name" "$args"; fi
if printf '%s\n' "$args" | grep -qx -- '-a'; then fail "the unknown flag -a is still sent"; else pass "no bare -a is sent"; fi
if printf '%s\n' "$args" | grep -q '^Review ready'; then pass "the headline is the title"; else fail "headline is not the title" "$args"; fi

# the picture: a real image file, never the "•" glyph, on the Omarchy road and the notify-send road
icon_after() { awk -v k="$1" 'prev==k {print; exit} {prev=$0}'; }
ic="$(printf '%s\n' "$args" | icon_after -i)"
case "$ic" in *.png) [ -r "$ic" ] && pass "Omarchy road carries a real icon file ($(basename "$ic"))" || fail "icon unreadable" "$ic" ;; *) fail "no icon on the Omarchy road" "$ic" ;; esac
printf '#!/bin/sh\nexit 1\n' >"$SHIM/omarchy-notification-send"
printf '#!/bin/sh\nfor a in "$@"; do printf "%%s\\n" "$a"; done >"%s/ns.args"\n' "$TMP" >"$SHIM/notify-send"
chmod +x "$SHIM/notify-send"
PATH="$SHIM:$PATH" YMIR_HOME="$TMP/home" YMIR_NOTIFY_ALLOW_TOAST=1 YMIR_NOTIFY_VAULT=0 YMIR_NOTIFY_OWNER_ROAD=0 YMIR_NOTIFY_CLICK_ROAD=none \
  bash "$DOOR" toast --title "Disk full" --target "file:$TMP/doc.md" >/dev/null 2>&1
ic="$(icon_after -i <"$TMP/ns.args")"
case "$ic" in *.png) pass "notify-send road (Debian, Ubuntu) carries a real icon file" ;; *) fail "notify-send icon" "$ic" ;; esac
grep -qx '•' "$TMP/ns.args" && fail "the bullet glyph is still sent as the icon" || pass "the bullet glyph is not sent as an icon"

# the cleaner, taken from the door itself
eval "$(sed -n '/^plain_title()/,/^}/p' "$DOOR")"
[ "$(plain_title '-a' Ymir)" = "a" ] && pass "a leading dash is dropped" || fail "dash kept"
got="$(plain_title 'ALERT a0d094ee54 [heimdall · garmr/CRITICAL] chmod (pid 1180930) denied' Ymir)"
[ "$got" = "ALERT chmod denied" ] && pass "machine tags, pid and hex id are removed" || fail "tags kept" "$got"
got="$(plain_title '[x · y/HIGH]' Ymir)"
[ "$got" = "Ymir has something for you to look at" ] && pass "pure noise becomes a plain sentence" || fail "noise kept" "$got"

# 3: the native roads, text through the environment, a quote can never become a command
eval "$(sed -n '/^native_toast()/,/^}/p' "$DOOR")"
rm -f "$SHIM"/*
printf '#!/bin/sh\nprintf "%%s|%%s|%%s\\n" "$YMIR_TOAST_APP" "$YMIR_TOAST_TITLE" "$YMIR_TOAST_BODY" >"%s/mac.out"\n' "$TMP" >"$SHIM/osascript"
chmod +x "$SHIM/osascript"
( PATH="$SHIM:/usr/bin:/bin"; native_toast Ymir "Disk is full on 'build'" 'free some space' )
[ "$(cat "$TMP/mac.out" 2>/dev/null)" = "Ymir|Disk is full on 'build'|free some space" ] && pass "macOS: osascript gets app, title and body" || fail "osascript" "$(cat "$TMP/mac.out" 2>/dev/null)"
rm -f "$SHIM"/*
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >"%s/tn.out"\n' "$TMP" >"$SHIM/terminal-notifier"; chmod +x "$SHIM/terminal-notifier"
( PATH="$SHIM:/usr/bin:/bin"; native_toast Ymir "Backup failed" "see Decisions" "$ROOT/apps/hlidskjalf/public/ymir-icon.png" )
grep -q -- '-appIcon .*ymir-icon.png' "$TMP/tn.out" 2>/dev/null && pass "macOS: terminal-notifier carries the picture" || fail "terminal-notifier" "$(cat "$TMP/tn.out" 2>/dev/null)"
rm -f "$SHIM"/*
printf '#!/bin/sh\nprintf "%%s|%%s\\n" "$YMIR_TOAST_TITLE" "$WSLENV" >"%s/win.out"\n' "$TMP" >"$SHIM/powershell.exe"
chmod +x "$SHIM/powershell.exe"
( PATH="$SHIM:/usr/bin:/bin"; native_toast Ymir 'Backup failed' 'see Decisions' )
grep -q '^Backup failed|.*YMIR_TOAST_TITLE' "$TMP/win.out" 2>/dev/null && pass "Windows/WSL: powershell gets the text and WSLENV forwards it" || fail "powershell" "$(cat "$TMP/win.out" 2>/dev/null)"

# 4: a problem opens the page that shows it
for src in ward:decisions review:reviews seat:runtime errand:fleet; do
  want="${src#*:}"; s="${src%%:*}"
  grep -qE "id: '$want'" "$ROOT/apps/hlidskjalf/src/data/realms.ts" && grep -q "$s" "$ROOT/bin/notify/send.sh" \
    && pass "$s opens the $want page (page exists)" || fail "$s → $want"
done
exit "$FAILED"
