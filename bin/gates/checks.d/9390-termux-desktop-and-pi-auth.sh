#!/usr/bin/env bash
# termux-desktop-and-pi-auth — 2026-12-25 (plan 461): the phone's `desktop stop` raised the desktop,
# because `desktop` ignored its arguments; and a pi 503 could not be told from a stale key.
gate termux-desktop "the phone's desktop door routes start, stop, restart and status to the right script, and seats both word orders" \
     bash "$ROOT/bin/host/tests/test_termux_desktop.sh"
gate pi-auth-check "pi's credential check names each provider's key without printing it, and tells a refused key from a 503" \
     bash "$ROOT/bin/pi/tests/test_pi_auth_check.sh"
