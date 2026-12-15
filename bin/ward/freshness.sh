#!/usr/bin/env bash
# freshness.sh — the freshness ward: every repeating duty declares its interval, and a stale one is named (plan 426).
#
#   bin/ward/freshness.sh check [--json]     one row per duty: fresh · STALE · NEVER · UNKNOWN · SKIP, with its age
#                                            and interval; exit 1 when any duty is STALE or NEVER
#   bin/ward/freshness.sh --derive [--json]  print the register it would write from the doors that exist today
#   bin/ward/freshness.sh cron [--apply]     the Nornir rows for the `safe` duties; --apply writes them into one
#                                            marked block of the home's config/cron.yaml
#   bin/ward/freshness.sh --version
#
# The register is the home's hodd/config/duties.yaml (door, interval, stamp, mend safe|ask|never). Its shape and the
# stamp kinds are in bin/ward/freshness.py's header. It mends nothing: it names the door, and the door mends.
# The trouble panel carries it as one row (`duties`), so the fleet read names a stale duty without a new door.
#
# Exit: 0 every duty fresh (or SKIP/UNKNOWN) · 1 a duty is STALE or NEVER (cron: a duty refused) · 2 usage.
#
# card:
#   id: freshness-ward
#   name: the freshness ward
#   does: say for every repeating duty whether it ran inside its declared interval, and give the clock the safe ones
#   when: a duty silently stopped; when did this last run; is a timer or cron job stale; duty register; freshness
#   run: bin/ward/freshness.sh check
#   effect: read
#   test: bin/ward/tests/test_freshness.sh
#   markers: freshness: N duties — N fresh, 0 STALE, 0 NEVER
#   house: ward
#   reason: the trouble panel and Eir measure state; nothing read whether a duty still runs on its clock
# end card
set -u
VERSION="1.0.0"
SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${SCRIPT_DIR%/bin/ward}"
case "${1:-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
HOME_R="${YMIR_HOME:-}"
[ -n "$HOME_R" ] || ymir_home_root HOME_R 2>/dev/null || true
[ -n "${HOME_R:-}" ] || { printf 'error: the home is unresolved\nhelp: set YMIR_HOME, or run bin/engine/ymir-install.sh\n' >&2; exit 2; }
STATE_R="${YMIR_STATE_DIR:-}"
if [ -z "$STATE_R" ] && declare -f hoard_state_dir >/dev/null 2>&1; then hoard_state_dir STATE_R 2>/dev/null || true; fi
[ -n "${STATE_R:-}" ] || STATE_R="$HOME_R/state"
exec python3 "$SCRIPT_DIR/freshness.py" "$ROOT" "$HOME_R" "$STATE_R" "$@"
