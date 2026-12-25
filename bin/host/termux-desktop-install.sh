#!/usr/bin/env bash
# termux-desktop-install.sh — seat the one desktop door on a Termux phone, and both word orders.
#
# Writes bin/host/termux-desktop.sh as $PREFIX/bin/desktop (its shebang set to Termux's own bash),
# and links the two missing word orders beside the two scripts that already do the work:
#   desktop-start -> start-desktop      stop-desktop -> desktop-stop
# start-desktop and desktop-stop are never changed. Whatever stood in a seat before, unless it
# was already the right thing, is kept as <name>.bak-<UTC stamp>, never deleted.
#
# Usage:
#   termux-desktop-install.sh [--prefix DIR]           install, then check
#   termux-desktop-install.sh [--prefix DIR] --check   report each of the five doors, change nothing
#
# Exit: 0 all five doors right · 1 a door is wrong (--check) · 2 usage · 3 start-desktop or
#       desktop-stop is absent, so there is nothing to route to.
#
# card:
#   id: termux-desktop-install
#   does: install the desktop dispatcher and the desktop-start and stop-desktop aliases into a Termux prefix
#   when: install the phone desktop door; desktop aliases; fix desktop stop on the phone; termux desktop install
#   run: bin/host/termux-desktop-install.sh [--prefix DIR] [--check]
#   effect: write
#   test: bin/host/tests/test_termux_desktop.sh
#   markers: doors: 5/5 right
#   reason: the dispatcher needs a seat in the Termux prefix, and nothing else installs into one
# end card
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/termux-desktop.sh"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
CHECK=0

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) [ $# -ge 2 ] || { echo "--prefix needs a directory" >&2; exit 2; }; PREFIX="$2"; shift 2 ;;
    --check)  CHECK=1; shift ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

BIN="$PREFIX/bin"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
for s in start-desktop desktop-stop; do
  if [ ! -f "$BIN/$s" ]; then
    echo "absent: $BIN/$s is not a script here; nothing to route to" >&2
    exit 3
  fi
done

# The door as it is seated: Termux's own bash on the first line when the prefix has one.
want_door() {
  if [ -x "$BIN/bash" ]; then printf '#!%s\n' "$BIN/bash"; tail -n +2 "$SRC"; else cat "$SRC"; fi
}

door_right() { [ -f "$BIN/desktop" ] && [ ! -L "$BIN/desktop" ] && [ -x "$BIN/desktop" ] && want_door | cmp -s - "$BIN/desktop"; }
link_right() { [ -L "$BIN/$1" ] && [ "$(readlink "$BIN/$1")" = "$2" ]; }

keep_aside() { # keep_aside <path> — move whatever stands there out of the way, never delete it
  if [ -e "$1" ] || [ -L "$1" ]; then mv -- "$1" "$1.bak-$STAMP" && echo "kept: $1.bak-$STAMP"; fi
}

if [ "$CHECK" -eq 0 ]; then
  if ! door_right; then
    keep_aside "$BIN/desktop"
    want_door >"$BIN/desktop.new.$$" && chmod 755 "$BIN/desktop.new.$$" && mv -- "$BIN/desktop.new.$$" "$BIN/desktop"
    echo "seated: $BIN/desktop"
  fi
  for pair in "desktop-start start-desktop" "stop-desktop desktop-stop"; do
    set -- $pair
    if ! link_right "$1" "$2"; then
      keep_aside "$BIN/$1"
      ln -s "$2" "$BIN/$1" && echo "linked: $BIN/$1 -> $2"
    fi
  done
fi

right=0
report() { if "$@"; then right=$((right+1)); echo "  ok    $label"; else echo "  WRONG $label"; fi; }
label="desktop        (the dispatcher)";       report door_right
label="start-desktop  (the raising script)";   report test -f "$BIN/start-desktop"
label="desktop-stop   (the lowering script)";  report test -f "$BIN/desktop-stop"
label="desktop-start  -> start-desktop";       report link_right desktop-start start-desktop
label="stop-desktop   -> desktop-stop";        report link_right stop-desktop desktop-stop
echo "doors: $right/5 right"
[ "$right" -eq 5 ]
