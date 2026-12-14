#!/usr/bin/env bash
# cron-guard.sh — the shipped tree must satisfy its own schedule.
#
# The Nornir scheduler runs every job from the REPO root (`home=$ROOT`), so in a
# cron line `bin/x.sh` ALWAYS means `<repo>/bin/x.sh`. Schedules differ per user
# and per seat — times, roles, which jobs — but the COMMANDS must resolve to a
# script that SHIPS in this repo. A line naming a script that lives only in the
# operator's home (or nowhere) is a job no other seat, and no fresh user, can run.
# This ward refuses it, and it is the same law the cron header already states
# ("every path must be a REPO-relative command (bin/…)").
#
# 2026-10-24: shipping is not running. The scheduler runs each command through
# `bash -lc "$cmd"`, so a bare `bin/x.sh` must carry its EXECUTE bit — a 644 script
# answers `rc=126 Permission denied`, and four Gná mail rows failed that way for a
# day while every existence check passed. Both halves are now one ward: a job names
# a script that ships AND can run.
#
#   cron-guard.sh            # check the effective cron and the shipped example
#   cron-guard.sh --all      # same
#   cron-guard.sh --version
#
# YMIR_SKIP_CRON_GUARD=1 is the LOUD override (RULES/46). It exists for one shape only:
# a row the OPERATOR's own home cron carries for a job that does not ship — a schedule a
# seat's runtime wrote, which no branch of this repo can fix and which would otherwise
# refuse every push from that seat. The skip prints what it skipped and why, so it is a
# sentence in the record, never a silent pass. A missing script the REPO's own cron or
# example names is never covered by it.
#
# Exit: 0 every referenced script ships · 1 a reference is missing · 2 usage.
set -u
VERSION="1.0.0"

_root() {
  local d; d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [ "$d" != "/" ]; do
    [ -d "$d/.pi" ] && [ -d "$d/RULES" ] && { printf '%s' "$d"; return 0; }
    d="$(dirname "$d")"
  done
  printf '%s' "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}
ROOT="$(_root)"
CODE="$ROOT"   # the ward's own tree: its libraries; ROOT becomes the repository judged
_t="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/target.py" "$ROOT" "$@")" || exit 2; eval "$_t"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  check|--all) ;;
  "") ;;
  *) printf 'error: unknown action %s\nhelp: cron-guard.sh [check|--all]\n' "${1-}" >&2; exit 2 ;;
esac

# The effective cron is the operator's (home) when it exists, plus the shipped
# example. The home is resolved through hoard-lib (Rule 07), never guessed.
_home=""
[ -r "$CODE/bin/vault/hoard-lib.sh" ] && . "$CODE/bin/vault/hoard-lib.sh"
command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root _home

CRONS=()
if [ -n "${YMIR_CRON_FILE:-}" ]; then CRONS+=("$YMIR_CRON_FILE"); fi
[ -n "$_home" ] && [ -f "$_home/config/cron.yaml" ] && CRONS+=("$_home/config/cron.yaml")
[ -f "$ROOT/config/cron.yaml" ] && CRONS+=("$ROOT/config/cron.yaml")
[ -f "$ROOT/config/cron.yaml.example" ] && CRONS+=("$ROOT/config/cron.yaml.example")

missing=0; unrunnable=0; seen=""
printf 'cron-guard[3]{finding,source,script}:\n'
for f in ${CRONS[@]+"${CRONS[@]}"}; do
  [ -r "$f" ] || continue
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    case " $seen " in *" $ref "*) continue ;; esac
    seen="$seen $ref"
    case "$f" in "$ROOT"/*) src="${f#"$ROOT"/}" ;; *) src="$f" ;; esac
    if [ ! -e "$ROOT/$ref" ]; then
      printf '  "a cron job names a script that does not ship","%s","%s"\n' "$src" "$ref"
      missing=$((missing + 1))
      continue
    fi
    # Existence is not runnability: the runner execs the bare path, so the execute
    # bit is part of shipping. 644 answers rc=126 and the row never runs again.
    if [ ! -x "$ROOT/$ref" ]; then
      printf '  "a cron job names a script it cannot execute (no execute bit)","%s","%s"\n' "$src" "$ref"
      unrunnable=$((unrunnable + 1))
    fi
  done < <(grep -vE '^[[:space:]]*#' "$f" 2>/dev/null | grep -oE 'bin/[A-Za-z0-9_./-]+\.sh' | sort -u)
done
# THE OTHER HALF (2026-12-14, P-0059): a job that ships must be scheduled in the home, or declined there by name.
# 24 built jobs ran nowhere for want of this. Only with a home schedule; judged against what main ships, so a
# branch that adds a row is not refused before its script has landed.
unwired=0
_mine="${YMIR_CRON_FILE:-${_home:+$_home/config/cron.yaml}}"
if [ -n "$_mine" ] && [ -f "$_mine" ] && [ -x "$CODE/bin/time/cron-rows.sh" ]; then
  _shipped="${YMIR_CRON_SHIPPED:-}"; _tmp=""
  if [ -z "$_shipped" ]; then
    _tmp="$(mktemp)"
    if git -C "$ROOT" show origin/main:.agents/config/cron.yaml.example >"$_tmp" 2>/dev/null; then _shipped="$_tmp"
    else _shipped="$ROOT/.agents/config/cron.yaml.example"; fi
  fi
  if [ -f "$_shipped" ]; then
    _owed="$(YMIR_CRON_SHIPPED="$_shipped" YMIR_CRON_FILE="$_mine" bash "$CODE/bin/time/cron-rows.sh" check 2>&1)" || {
      printf '%s\n' "$_owed" >&2; unwired=1
      printf '  "a shipped job is neither scheduled nor declined in the home","%s","bin/time/cron-rows.sh check"\n' "$_mine"
    }
  fi
  [ -n "$_tmp" ] && rm -f "$_tmp"
fi
if [ "$missing" -eq 0 ] && [ "$unrunnable" -eq 0 ] && [ "$unwired" -eq 0 ]; then
  printf '  "none","","every referenced script ships in the repo and can be executed"\n'
  exit 0
fi
# The loud override: only for a HOME-cron row, never for the repo's own schedule.
if [ "${YMIR_SKIP_CRON_GUARD:-0}" = 1 ]; then
  printf 'cron-guard: SKIPPED on purpose (YMIR_SKIP_CRON_GUARD=1) — %s missing, %s without an execute bit\n' "$missing" "$unrunnable" >&2
  printf 'cron-guard: the row is in the OPERATOR'"'"'S OWN home cron, not in this tree'"'"'s schedule; the reason belongs in the handoff packet\n' >&2
  exit 0
fi
[ "$missing" -gt 0 ] && printf 'cron-guard: %s referenced script(s) do not ship in the repo\nhelp: jobs run from the REPO root, so bin/… always means the repo — a script kept only in a home cannot resolve; move it into the repo (bin/…) or reference it absolutely where the runner allows it\n' "$missing" >&2
[ "$unrunnable" -gt 0 ] && printf 'cron-guard: %s referenced script(s) shipped without an execute bit\nhelp: the scheduler runs a bare `bin/…` through `bash -lc`, so the file must be executable — `chmod +x <script> && git update-index --chmod=+x <script>`; a 644 script answers rc=126 and the row silently never runs again\n' "$unrunnable" >&2
exit 1
