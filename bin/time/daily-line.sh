#!/usr/bin/env bash
# daily-line.sh — THE daily line: what moved, what is blocked, what is owed — written from the record,
# never typed from memory.
#
# WHY THIS FILE EXISTS (documentation design, 2026-11-01 §7): the design counts every kind of page and
# names exactly two broken links. The handoff was the first (bin/agents/report.sh closed it). This is the
# second: "the daily line stopped — the Nornir briefing runs, the written day does not." Fourteen logs
# exist and the newest was six days old, so a week of measurement lived only in a conversation.
#
# WHAT IT READS — and nothing else:
#   * the handoffs written today (state/eindri-reports/*.md, by their own date sections)
#   * what moved today, from the record (below)
# The cards half (Plane's blocked cards, read with PLANE_API_BASE + PLANE_API_TOKEN) left with the board on
# 2026-12-11 (Gimlé plan 359).
#
# Usage:
#   daily-line.sh                 # append today's line to the vault's daily log
#   daily-line.sh --date 2026-11-01
#   daily-line.sh --dry-run       # print it, write nothing
#
# Since plan 252 it also says WHAT MOVED today (bin/time/daily_moved.py): commits in the home and in every project
# checked out on this seat, mail sent, meetings recorded — only what earlier runs today did not log, so it may run
# several times a day; a run with nothing new writes nothing.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'daily-line.sh — THE daily line: what moved, what is blocked, what is owed — written from the record, never typed from memory.'; exit 0 ;; esac; fi
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
STATE="${YMIR_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir}"
DAY="$(date +%F)"; DRY=0
while [ $# -gt 0 ]; do
  case "$1" in --date) DAY="${2:?date}"; shift 2 ;; --dry-run) DRY=1; shift ;; *) printf 'error: unknown flag %s\n' "$1" >&2; exit 2 ;; esac
done

BODY="$(python3 - "$STATE" "$DAY" <<'PY'
import os, sys, re, datetime
state, day = sys.argv[1], sys.argv[2]
def read(p):
    try: return open(p, errors="replace").read()
    except OSError: return ""
# 1) the handoffs written today
reports = []
d = os.path.join(state, "eindri-reports")
if os.path.isdir(d):
    for f in sorted(os.listdir(d)):
        if not f.endswith(".md"): continue
        txt = read(os.path.join(d, f))
        if day not in txt: continue
        sec = [s for s in txt.split("\n## ") if s.startswith(day) or day in s.split("\n")[0]]
        head = sec[-1] if sec else txt
        def field(k):
            m = re.search(r'"%s","([^"]*)"' % k, head)
            return m.group(1) if m else ""
        reports.append((f[:-3], field("state"), field("next"), field("not_verified")))
print(f"handoffs today: {len(reports)}")
for r in reports:
    print(f"  · {r[0]} — {r[1] or 'state unread'}; next: {r[2] or 'not stated'}")
    if r[3]:
        print(f"    unproven: {r[3]}")
PY
)"

CARDS=""   # the cards half left with the board (Gimlé plan 359)

# 3) what moved today, from the record (plan 252): commits in the home and in every project checked out here, mail
#    sent, meetings recorded. It returns only what earlier runs today did not log, so this can run several times a day.
MOVED=""
HOME_DIR="${YMIR_HOME:-}"
if [ -z "$HOME_DIR" ] && [ -r "$ROOT/bin/vault/hoard-lib.sh" ]; then
  . "$ROOT/bin/vault/hoard-lib.sh" >/dev/null 2>&1 || true
  command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root HOME_DIR
fi
if [ -n "$HOME_DIR" ] && [ -d "$HOME_DIR" ]; then
  MOVED="$(python3 "$ROOT/bin/time/daily_moved.py" --home "$HOME_DIR" --root "$ROOT" --state "$STATE" --date "$DAY" \
    $( [ "$DRY" = 1 ] && printf -- '--dry-run' ) 2>/dev/null || true)"
fi

# Nothing new since the last run: write nothing (a log of empty lines is noise, not a record).
if [ -z "${MOVED// }" ] && printf '%s' "$BODY" | grep -q '^handoffs today: 0'; then
  printf 'daily-line[1]{day,appended}:\n  "%s",false\n' "$DAY"; exit 0
fi

ENTRY="daily line${CARDS:+
$CARDS}${BODY:+
$BODY}${MOVED:+
$MOVED}"
if [ "$DRY" = 1 ]; then
  printf '%s\n' "$ENTRY"; exit 0
fi
bash "$ROOT/bin/records/daily-log.sh" add "$ENTRY" --actor nornir --tag daily-line
printf 'daily-line[1]{day,appended}:\n  "%s",true\n' "$DAY"
