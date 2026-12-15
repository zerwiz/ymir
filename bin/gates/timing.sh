#!/usr/bin/env bash
# timing.sh — the gate time budget: a gate over 70% of its limit is named, and becomes a P-row.
#
# Plan 445 item 4 (P-0130): ci-verify.sh writes one `name<TAB>ms` line per gate to the timing
# file. This door reads it with the job's limit (default 2700 s = the workflow's 45 minutes),
# and calls a gate over 70% of it slow.
#
# Usage:
#   timing.sh report --file FILE [--limit SEC]   # TOON rows, slowest first; exit 1 if any slow
#   timing.sh check  --file FILE [--limit SEC]   # names each slow gate; exit 1 if any slow
#   timing.sh file   --file FILE --project ymir --owner <seat> [--where HOST] [--limit SEC]
#                                                # file one P-row per slow gate (deduplicated)
#   timing.sh sync   --file FILE --repo owner/repo [--limit SEC]
#                                                # open/update ONE GitHub issue labelled gate-budget
#                                                # while a gate is slow; close it when none is
#   timing.sh --version
# Env: YMIR_GATE_LIMIT_SEC (default 2700) · YMIR_GATE_SLOW_PCT (default 70)
# Exit: 0 within budget · 1 a slow gate / nothing to do · 2 usage · 3 unavailable.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
VERSION="1.0.0"
usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; }
ACTION=""; FILE=""; LIMIT="${YMIR_GATE_LIMIT_SEC:-2700}"; PCT="${YMIR_GATE_SLOW_PCT:-70}"; PROJECT=""; OWNER=""; WHERE="$(hostname -s 2>/dev/null || echo unknown)"; REPO=""
while [ $# -gt 0 ]; do
  case "$1" in
    report|check|file|sync) ACTION="$1"; shift ;;
    --file) FILE="${2-}"; shift 2 ;;
    --limit) LIMIT="${2-}"; shift 2 ;;
    --pct) PCT="${2-}"; shift 2 ;;
    --project) PROJECT="${2-}"; shift 2 ;;
    --owner) OWNER="${2-}"; shift 2 ;;
    --where) WHERE="${2-}"; shift 2 ;;
    --repo) REPO="${2-}"; shift 2 ;;
    -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
    -h|--help|"") usage; exit 0 ;;
    *) printf 'error: unknown argument %s\nhelp: timing.sh report|check|file|sync --file FILE\n' "$1" >&2; exit 2 ;;
  esac
done
[ -n "$ACTION" ] || { usage >&2; exit 2; }
[ -n "$FILE" ] && [ -r "$FILE" ] || { printf 'timing: no timing file at %s\nhelp: ci-verify.sh writes it (YMIR_GATE_TIMING)\n' "${FILE:-<none>}" >&2; exit 2; }
case "$LIMIT$PCT" in *[!0-9]*) printf 'error: --limit and --pct are whole numbers\n' >&2; exit 2 ;; esac

# Emit `name<TAB>seconds<TAB>slow(0|1)` lines, slowest first.
_rows() {
  python3 - "$FILE" "$LIMIT" "$PCT" <<'PY'
import sys
path, limit, pct = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rows = []
for line in open(path, encoding="utf-8", errors="replace"):
    parts = line.rstrip("\n").split("\t")
    if len(parts) != 2 or not parts[1].isdigit():
        continue
    ms = int(parts[1]); secs = ms / 1000.0
    rows.append((parts[0], secs, 1 if secs * 100 > limit * pct else 0))
for name, secs, slow in sorted(rows, key=lambda r: (-r[1], r[0])):
    print(f"{name}\t{secs:.1f}\t{slow}")
PY
}

do_report() {
  printf 'gate_budget[%s]{gate,seconds,limit,status}:\n' "$( _rows | wc -l | tr -d ' ')"
  local any=0 name secs slow
  while IFS=$'\t' read -r name secs slow; do
    [ -n "$name" ] || continue
    if [ "$slow" = 1 ]; then printf '  "%s","%s","%s","SLOW — over %s%% of the limit"\n' "$name" "$secs" "$LIMIT" "$PCT"; any=1
    else printf '  "%s","%s","%s","ok"\n' "$name" "$secs" "$LIMIT"; fi
  done < <(_rows)
  [ "$any" = 0 ]
}
do_check() {
  local any=0 name secs slow
  while IFS=$'\t' read -r name secs slow; do
    [ "$slow" = 1 ] || continue
    printf 'slow gate: %s ran %ss — over %s%% of the %ss limit; split it or file a P-row\n' "$name" "$secs" "$PCT" "$LIMIT" >&2
    any=1
  done < <(_rows)
  [ "$any" = 0 ]
}
do_file() {
  [ -n "$PROJECT" ] && [ -n "$OWNER" ] || { printf 'error: file needs --project and --owner\n' >&2; exit 2; }
  local door="${PROBLEM_DOOR:-$ROOT/bin/records/problem.sh}"
  [ -x "$door" ] || { printf 'unavailable: %s is missing\n' "$door" >&2; exit 3; }
  local reg name secs slow rc=0
  if ! reg="$(bash "$door" path "$PROJECT" 2>/dev/null)" || [ -z "$reg" ]; then
    printf 'unavailable: no register for %s\n' "$PROJECT" >&2; exit 3
  fi
  while IFS=$'\t' read -r name secs slow; do
    [ "$slow" = 1 ] || continue
    if [ -r "$reg" ] && grep -q "\"slow gate ${name} " "$reg" && \
       grep "\"slow gate ${name} " "$reg" | grep -qE '"(open|doing)"'; then
      printf 'timing: %s is already an open P-row\n' "$name"
      continue
    fi
    out="$(bash "$door" add "$PROJECT" \
      --what "slow gate ${name} ran ${secs}s — over ${PCT}% of the ${LIMIT}s whole-tree limit (plan 445)" \
      --evidence "bin/gates/timing.sh check --file ${FILE} (${secs}s of ${LIMIT}s)" \
      --owner "$OWNER" --where "$WHERE" --plan 445 2>&1)" || { printf '%s\n' "$out" >&2; rc=1; continue; }
    printf 'timing: %s\n' "$out" | grep -oE 'filed P-[0-9]+' | head -1 || true
  done < <(_rows)
  return "$rc"
}
do_sync() {
  [ -n "$REPO" ] || { printf 'error: sync needs --repo owner/repo\n' >&2; exit 2; }
  command -v gh >/dev/null 2>&1 || { printf 'unavailable: gh is not installed\n' >&2; exit 3; }
  [ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ] || { printf 'unavailable: no GitHub token — nothing written\n' >&2; exit 3; }
  local slow table n body title
  slow="$(_rows | awk -F'\t' '$3==1')"
  if [ -z "$slow" ]; then
    local nums; nums="$(gh issue list --repo "$REPO" --label gate-budget --state open --json number --jq '.[].number' 2>/dev/null || true)"
    for n in $nums; do gh issue close "$n" --repo "$REPO" --comment "every gate is back inside 70% of the limit" >/dev/null 2>&1 || true; printf 'timing: closed #%s\n' "$n"; done
    return 0
  fi
  table="$(printf '%s\n' "$slow" | LIMIT="$LIMIT" PCT="$PCT" awk -F'\t' '{printf "- **%s** — %ss (limit %ss, over %s%%)\n", $1, $2, ENVIRON["LIMIT"], ENVIRON["PCT"]}')"
  title="gate over 70% of its limit: $(printf '%s\n' "$slow" | head -1 | cut -f1)"
  body="$(printf '<!-- gate-budget: filed and updated by bin/gates/timing.sh from the newest whole-tree run on main. -->\n\n%s\n' "$table")"
  local nums; nums="$(gh issue list --repo "$REPO" --label gate-budget --state open --json number --jq '.[].number' 2>/dev/null || true)"
  gh label create gate-budget --repo "$REPO" --description "a gate is over 70% of its time limit (plan 445)" --color "FBCA04" >/dev/null 2>&1 || true
  n="$(printf '%s\n' "$nums" | head -1)"
  if [ -n "$n" ]; then
    printf '%s' "$body" | gh issue edit "$n" --repo "$REPO" --title "$title" --body-file - >/dev/null || { printf 'unavailable: could not update issue #%s\n' "$n" >&2; exit 3; }
    printf 'timing: updated #%s\n' "$n"
  else
    printf '%s' "$body" | gh issue create --repo "$REPO" --title "$title" --body-file - --label gate-budget >/dev/null || { printf 'unavailable: could not open the gate-budget issue\n' >&2; exit 3; }
    printf 'timing: opened the one gate-budget issue\n'
  fi
  return 1
}
case "$ACTION" in
  report) do_report ;;
  check)  do_check ;;
  file)   do_file ;;
  sync)   do_sync ;;
esac
