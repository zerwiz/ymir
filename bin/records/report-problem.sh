#!/usr/bin/env bash
# report-problem.sh — a person's (or a job's) "this is broken": one register row, then a wake to the arm holder.
# card:
#   id: report-problem
#   does: file a reported problem in the home's problem register and wake the arm holder
#   when: report a problem; the Report a problem button; tell someone this is broken
#   run: bin/records/report-problem.sh --page <page> --text "<what is wrong>"
#   effect: write, network
#   test: bin/records/tests/test_report_problem.sh
#   reason: problem.sh files a row but wakes nobody; an app's button needs both in one act with fixed arguments
# end card
#
#   report-problem.sh --page <page> --text "<words>" [--who <name>] [--where <machine>] [--project ymir]
#                     [--evidence "<command>"] [--no-wake]
#   report-problem.sh --wake-only --text "<words>"
#
# The row's owner is this seat's primary (the roster), who hands it to an agent. The wake goes to this machine's
# arm; with no arm here, to the first machine that holds one (bin/fleet/arm-send.sh).
# Env: REPORT_PROBLEM_DOOR (problem.sh) · REPORT_ARM (rodd-arm.sh) · REPORT_ARM_SEND (arm-send.sh) — test stubs.
# Exit: 0 filed and woken · 1 refused or not filed · 2 usage · 4 filed, but no arm could be woken.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DOOR="${REPORT_PROBLEM_DOOR:-$SCRIPT_DIR/problem.sh}"
ARM="${REPORT_ARM:-$ROOT/bin/voice/rodd-arm.sh}"
ARM_SEND="${REPORT_ARM_SEND:-$ROOT/bin/fleet/arm-send.sh}"

page="" text="" who="" where="" project="ymir" evidence="" wake=1 file=1
while [ $# -gt 0 ]; do
  case "$1" in
    --page) page="${2-}"; shift 2 ;;
    --text) text="${2-}"; shift 2 ;;
    --who) who="${2-}"; shift 2 ;;
    --where) where="${2-}"; shift 2 ;;
    --project) project="${2-}"; shift 2 ;;
    --evidence) evidence="${2-}"; shift 2 ;;
    --no-wake) wake=0; shift ;;
    --wake-only) file=0; shift ;;
    -h|--help) sed -n '12,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'error: unknown flag %s\n' "$1" >&2; exit 2 ;;
  esac
done

one_line() { printf '%s' "$1" | tr '\r\n\t' '   ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c "1-$2"; }
text="$(one_line "$text" 900)"
page="$(one_line "$page" 80)"
who="$(one_line "$who" 60)"
[ -n "$text" ] || { printf 'error: --text is empty; a report says what is wrong\n' >&2; exit 2; }

wake_arm() {  # <line> → prints where it went; 0 when an arm took it
  local line=$1 out h
  if out="$(timeout 60 bash "$ARM" tell --from "report-a-problem" "$line" 2>&1)"; then
    printf 'arm woken on this machine\n'; return 0
  fi
  for h in $(timeout 90 bash "$ARM_SEND" --who 2>/dev/null | awk -F'\t' '$2 == "held" {print $1}'); do
    if timeout 60 bash "$ARM_SEND" "$h" "$line" >/dev/null 2>&1; then
      printf 'arm woken on %s\n' "$h"; return 0
    fi
  done
  printf 'no arm could be woken\n'; return 1
}

if [ "$file" = 0 ]; then
  wake_arm "$text" && exit 0
  exit 4
fi

[ -n "$page" ] || { printf 'error: --page names where it was seen\n' >&2; exit 2; }
home="${YMIR_HOME:-}"
if [ -z "$home" ]; then
  # shellcheck source=bin/vault/hoard-lib.sh
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null && ymir_home_root home 2>/dev/null
fi
owner="$(python3 -c '
import sys, yaml
roster = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
print(str((roster.get("seats") or {}).get(sys.argv[2], {}).get("primary") or ""))
' "$home/hodd/identity/seats.yaml" "$(hostname -s)" 2>/dev/null)"
[ -n "$owner" ] || owner="arm-holder"
[ -n "$where" ] || where="$(hostname -s)"
[ -n "$evidence" ] || evidence="reported from the $page page${who:+ by $who} at $(date -u +%Y-%m-%dT%H:%M:%SZ)"

out="$(bash "$DOOR" add "$project" --what "$text" --evidence "$evidence" --owner "$owner" --where "$where" 2>&1)"; rc=$?
id="$(printf '%s\n' "$out" | grep -oE 'filed P-[0-9]+' | grep -oE 'P-[0-9]+' | head -1)"
if [ -z "$id" ]; then
  printf 'report-problem: not filed (rc %s)\n%s\n' "$rc" "$out" >&2
  exit 1
fi
[ "$rc" = 0 ] || printf 'report-problem: %s is written here but not yet shipped to the other seats\n' "$id" >&2
printf 'filed %s\n' "$id"
[ "$wake" = 1 ] || exit 0
wake_arm "problem $id reported on the $page page: $text — assign an agent (bin/records/problem.sh move $project $id …)" && exit 0
exit 4
