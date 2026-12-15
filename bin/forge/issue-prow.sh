#!/usr/bin/env bash
# issue-prow.sh — the heart's issue (main-red or gate-budget) becomes ONE P-row, and closes when it closes.
#
# Plan 445 item 2: a red main opens a P-row and blocks merges until fixed. The GitHub workflow
# opens the main-red issue; this door, run on the heart, files or updates the register row through
# bin/records/problem.sh (deduplicated by issue number) and moves it fixed when the issue closes.
#
# Usage:
#   issue-prow.sh --label main-red|gate-budget --issue <n> --title "<title>" --state open|closed
#                 [--repo owner/repo] [--project ymir] [--owner <seat>] [--where HOST]
# Env: ISSUE_PROW_DOOR (override bin/records/problem.sh, for tests).
# Exit: 0 filed/moved/nothing to do · 1 refused · 2 usage · 3 home door unavailable.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
DOOR="${ISSUE_PROW_DOOR:-$ROOT/bin/records/problem.sh}"
LABEL=""; ISSUE=""; TITLE=""; STATE=""; REPO=""; PROJECT="ymir"; OWNER=""; WHERE="$(hostname -s 2>/dev/null || echo unknown)"
while [ $# -gt 0 ]; do
  case "$1" in
    --label) LABEL="${2-}"; shift 2 ;;
    --issue) ISSUE="${2-}"; shift 2 ;;
    --title) TITLE="${2-}"; shift 2 ;;
    --state) STATE="${2-}"; shift 2 ;;
    --repo) REPO="${2-}"; shift 2 ;;
    --project) PROJECT="${2-}"; shift 2 ;;
    --owner) OWNER="${2-}"; shift 2 ;;
    --where) WHERE="${2-}"; shift 2 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'error: unknown argument %s\n' "$1" >&2; exit 2 ;;
  esac
done
case "$LABEL" in main-red|gate-budget) ;; *) printf 'error: --label must be main-red or gate-budget\n' >&2; exit 2 ;; esac
case "$ISSUE" in ''|*[!0-9]*) printf 'error: --issue needs a number\n' >&2; exit 2 ;; esac
case "$STATE" in open|closed) ;; *) printf 'error: --state must be open or closed\n' >&2; exit 2 ;; esac
[ -n "$TITLE" ] || TITLE="(no title)"
[ -x "$DOOR" ] || { printf 'unavailable: %s is missing\n' "$DOOR" >&2; exit 3; }
REG="$(bash "$DOOR" path "$PROJECT" 2>/dev/null)" || { printf 'unavailable: no register for %s\n' "$PROJECT" >&2; exit 3; }
[ -n "$REG" ] || { printf 'unavailable: no register path for %s\n' "$PROJECT" >&2; exit 3; }

one_line() { printf '%s' "$1" | tr '\r\n\t' '   ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-300; }
TITLE="$(one_line "$TITLE")"
KEY="issue #$ISSUE"

# Find the open row for this issue, if any: print the P-id.
find_open() {
  [ -r "$REG" ] || return 0
  python3 - "$REG" "$KEY" <<'PY'
import re, sys
path, key = sys.argv[1], sys.argv[2]
for line in open(path, encoding="utf-8", errors="replace"):
    if '"P-' not in line or key not in line:
        continue
    m = re.search(r'"(P-\d+)"', line)
    if not m:
        continue
    # the state field is the 7th in the row; a closed row is not touched
    fields = re.findall(r'"((?:[^"\\]|\\.)*)"', line)
    if len(fields) >= 9 and fields[6] in ("open", "doing") and fields[0].startswith("P-"):
        print(fields[0]); break
PY
}

if [ "$STATE" = open ]; then
  existing="$(find_open)"
  if [ -n "$existing" ]; then
    printf 'issue-prow: %s is already %s\n' "$KEY" "$existing"
    exit 0
  fi
  [ -n "$OWNER" ] || OWNER="arm-holder"
  if [ "$LABEL" = main-red ]; then
    WHAT="main is red: $TITLE ($KEY)"
  else
    WHAT="slow gate: $TITLE ($KEY)"
  fi
  EV="gh issue $KEY${REPO:+ on $REPO}; bin/gates/ci-verify.sh"
  out="$(bash "$DOOR" add "$PROJECT" --what "$WHAT" --evidence "$EV" --owner "$OWNER" --where "$WHERE" --plan 445 2>&1)" || {
    printf 'issue-prow: refused filing %s: %s\n' "$KEY" "$out" >&2; exit 1; }
  printf '%s\n' "$out" | grep -oE 'filed P-[0-9]+' | head -1 || printf 'issue-prow: %s filed\n' "$KEY"
  exit 0
fi

# closed: resolve the open row that names this issue, if one stands
pid="$(find_open)"
if [ -z "$pid" ]; then
  printf 'issue-prow: %s has no open P-row — nothing to close\n' "$KEY"
  exit 0
fi
WHY="${REPO:+on $REPO }$KEY is closed"
if [ "$LABEL" = main-red ]; then
  EVID="main is green again ($KEY closed)"
else
  EVID="every gate is back inside the time budget ($KEY closed)"
fi
out="$(bash "$DOOR" move "$PROJECT" "$pid" --by issue-prow --state fixed --evidence "$EVID" --why "$WHY" 2>&1)" || {
  printf 'issue-prow: could not move %s: %s\n' "$pid" "$out" >&2; exit 1; }
printf 'issue-prow: %s -> fixed\n' "$pid"
exit 0
