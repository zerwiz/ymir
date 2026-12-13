#!/usr/bin/env bash
# github-reach-lib.sh — a GitHub call that rides out an address that does not answer (2026-12-13).
#
# WHY: from one LAN, one of the addresses DNS hands out for GitHub stopped answering, and the other kept
# answering. About half of all calls timed out, and every door that met one ended `failed`: the home's clock
# ("fetch failed"), the warden doors ("no GitHub identity answers"), the SSH-keys ward ("curl: (28)"). The
# network is fixed at the router or the ISP. The house's job is to not break on it.
#
# What it gives, sourced:
#   github_call <cmd…>       run a GitHub call (gh, git, curl). A NETWORK failure (timeout, refused, DNS) is
#                            tried again, up to GITHUB_REACH_TRIES times (default 4), with a short wait between
#                            (GITHUB_REACH_BACKOFF, seconds, default "2 5 10"). Each try is a new process, so a
#                            new resolve, which often lands on the address that answers. An AUTH or PERMISSION
#                            failure is never tried again: it returns the command's own code at once.
#                            Returns: the command's code, or 75 (EX_TEMPFAIL) when every try failed on the network.
#   github_tempfail <door>   the one plain line, then exit 75: "<door>: GitHub did not answer — skipped this pass".
#   GITHUB_RC_TEMPFAIL=75    a unit that counts 75 as success (SuccessExitStatus=75) ends clean on it.
#
# THE STAMP: every call writes <state>/github-reach.json. A success clears the streak; a call that never got an
# answer keeps `first_fail` (the start of the streak) and moves `last_fail`. The trouble panel's `github` row reads it
# and turns RED when the streak is older than its line (an hour), so a long outage is still seen.
# GITHUB_REACH_STAMP overrides the path (a test seam); GITHUB_REACH_STAMP=off writes nothing.
# blocking-door: library — sourced, never run; its one loop is bounded by GITHUB_REACH_TRIES (default 4 tries)
GITHUB_RC_TEMPFAIL=75
GITHUB_REACH_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# A refusal that is GitHub's (or the login's) own answer. It wins over every network word below.
_GITHUB_REACH_REFUSED='HTTP 40[1349]|bad credentials|authentication failed|requires authentication|permission denied|not logged in|gh auth login|resource not accessible|repository not found|could not read username|invalid username or password|access denied'
# A failure where nothing answered.
_GITHUB_REACH_NET='timed? ?out|timeout|connection refused|could not resolve|no such host|name resolution|name or service not known|network is unreachable|no route to host|error connecting to|failed to connect|connection reset|connection closed|tls handshake|context deadline exceeded|unexpected eof|empty reply from server|curl: \((6|7|28|35|52|56)\)'

github_reach_is_net() {  # <command name> <rc> <stderr text> — 0 when the failure is the network's
  local cmd="${1##*/}" rc="$2" err="$3"
  [ "$rc" = 0 ] && return 1
  printf '%s' "$err" | grep -qiE "$_GITHUB_REACH_REFUSED" && return 1
  # curl's own codes, for a curl run with -s and no -S: 6 resolve · 7 connect · 28 timeout · 35 TLS · 52/56 no reply
  if [ "$cmd" = curl ]; then case "$rc" in 6|7|28|35|52|56) return 0 ;; esac; fi
  printf '%s' "$err" | grep -qiE "$_GITHUB_REACH_NET"
}

_github_reach_stamp_path() {
  if [ -n "${GITHUB_REACH_STAMP:-}" ]; then printf '%s' "$GITHUB_REACH_STAMP"; return 0; fi
  local state="${YMIR_STATE_DIR:-}"
  if [ -z "$state" ]; then
    if ! declare -f hoard_state_dir >/dev/null 2>&1 && [ -r "$GITHUB_REACH_LIB_DIR/../vault/hoard-lib.sh" ]; then
      # shellcheck source=bin/vault/hoard-lib.sh
      . "$GITHUB_REACH_LIB_DIR/../vault/hoard-lib.sh" 2>/dev/null || true
    fi
    declare -f hoard_state_dir >/dev/null 2>&1 && hoard_state_dir state 2>/dev/null
  fi
  [ -n "$state" ] && printf '%s/github-reach.json' "$state"
}

_github_reach_stamp() {  # ok|fail <what> — keep the streak; never fail the caller over it
  local path now first=0 fails=0 old
  path="$(_github_reach_stamp_path)" || return 0
  [ -n "$path" ] && [ "$path" != off ] || return 0
  mkdir -p "$(dirname "$path")" 2>/dev/null || return 0
  now="$(date +%s)"
  if [ "$1" = ok ]; then
    printf '{"first_fail": 0, "last_fail": 0, "fails": 0, "last_ok": %s, "what": "%s"}\n' "$now" "$2" >"$path.$$" 2>/dev/null \
      && mv -f "$path.$$" "$path" 2>/dev/null
    return 0
  fi
  if [ -r "$path" ]; then
    old="$(cat "$path" 2>/dev/null)"
    first="$(printf '%s' "$old" | sed -n 's/.*"first_fail": *\([0-9]*\).*/\1/p')"
    fails="$(printf '%s' "$old" | sed -n 's/.*"fails": *\([0-9]*\).*/\1/p')"
  fi
  [ "${first:-0}" -gt 0 ] 2>/dev/null || first="$now"
  printf '{"first_fail": %s, "last_fail": %s, "fails": %s, "last_ok": %s, "what": "%s"}\n' \
    "$first" "$now" "$(( ${fails:-0} + 1 ))" \
    "$(printf '%s' "${old:-}" | sed -n 's/.*"last_ok": *\([0-9]*\).*/\1/p' | grep . || echo 0)" "$2" >"$path.$$" 2>/dev/null \
    && mv -f "$path.$$" "$path" 2>/dev/null
  return 0
}

github_call() {  # <cmd…> — the call's own code, or 75 when GitHub never answered
  local tries="${GITHUB_REACH_TRIES:-4}" i=1 rc out err wait
  # shellcheck disable=SC2206
  local waits=(${GITHUB_REACH_BACKOFF:-2 5 10})
  out="$(mktemp)" || { "$@"; return; }
  err="$(mktemp)" || { rm -f "$out"; "$@"; return; }
  while :; do
    "$@" >"$out" 2>"$err"; rc=$?
    if ! github_reach_is_net "$1" "$rc" "$(cat "$err")"; then
      cat "$out"; cat "$err" >&2; rm -f "$out" "$err"
      [ "$rc" = 0 ] && _github_reach_stamp ok "${1##*/}"
      return "$rc"
    fi
    [ "$i" -ge "$tries" ] && break
    wait="${waits[$((i - 1))]:-${waits[${#waits[@]}-1]:-2}}"
    printf 'github-reach: %s did not reach GitHub (try %s of %s) — again in %ss\n' "${1##*/}" "$i" "$tries" "$wait" >&2
    sleep "$wait"
    i=$((i + 1))
  done
  cat "$err" >&2; rm -f "$out" "$err"
  _github_reach_stamp fail "${1##*/}"
  return "$GITHUB_RC_TEMPFAIL"
}

github_tempfail() {  # <door> — the one plain line, then exit 75
  printf '%s: GitHub did not answer — skipped this pass\n' "${1:-github}" >&2
  exit "$GITHUB_RC_TEMPFAIL"
}
