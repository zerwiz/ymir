#!/usr/bin/env bash
# card:
#   id: pr-replay
#   name: Replay a stuck pull-request step
#   does: release a stale judge claim, clear a voided verdict and re-seat the judge once for a pull request
#   when: judge loop stuck; stale judge claim; voided approval; a step no hand can move
#   run: bin/forge/pr-replay.sh <pr> --repo owner/name
#   effect: write, network
#   test: bin/forge/tests/test_verdict_record.sh
#   reason: plan 439 — a stuck step was moved aside by hand; the arm replays it once through one door
# end card
#
# pr-replay.sh — the replay door for the judge-to-merge chain (plan 439). It is the arm's act, never by hand:
#   1. releases this PR's judge claim (claim.sh release)
#   2. clears a voided verdict for the head (moves .acted / .said-void / .held aside, never deletes)
#   3. re-seats the judge once through the review spine, with a .replayed marker so a loop cannot spin.
#
# Usage: bin/forge/pr-replay.sh <pr> --repo owner/name [--head <sha>] [--project <path>] [--force]
# Exit: 0 replayed (or already replayed) · 1 a fault · 2 usage.
set -u
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
VERSION="1.0.0"
case "${1-}" in
  -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
esac
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
STATE="${BROKK_STATE_OVERRIDE:-${YMIR_STATE_DIR:-}}"
[ -n "$STATE" ] || { hoard_state_dir STATE 2>/dev/null || true; }
[ -n "$STATE" ] || { printf 'pr-replay: the state dir is unresolved\n' >&2; exit 1; }

PR=""; REPO=""; HEAD=""; PROJECT="${YMIR_REPLAY_PROJECT:-$ROOT}"; FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2-}"; shift 2 ;;
    --head) HEAD="${2-}"; shift 2 ;;
    --project) PROJECT="${2-}"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -*) printf 'pr-replay: unknown option %s\n' "$1" >&2; exit 2 ;;
    *) PR="$1"; shift ;;
  esac
done
case "$PR" in ''|*[!0-9]*) printf 'pr-replay: a pull request number is required\nhelp: pr-replay.sh <pr> --repo owner/name\n' >&2; exit 2 ;; esac
[ -n "$REPO" ] || { printf 'pr-replay: --repo owner/name is required\n' >&2; exit 2; }

URL="https://github.com/$REPO/pull/$PR"
if [ -z "$HEAD" ]; then
  if command -v gh >/dev/null 2>&1; then
    HEAD="$(gh pr view "$PR" -R "$REPO" --json headRefOid -q .headRefOid 2>/dev/null | tr -d '[:space:]' || true)"
  fi
fi
[ -n "$HEAD" ] || { printf 'pr-replay: cannot read the head of %s#%s\n' "$REPO" "$PR" >&2; exit 1; }
case "$HEAD" in *[!0-9a-f]*) printf 'pr-replay: the head is not a commit id: %s\n' "$HEAD" >&2; exit 1 ;; esac

SLUG="$(printf '%s' "$REPO" | tr 'A-Z' 'a-z')"
RID="pr-$(printf '%s' "$SLUG" | sed 's|/|--|g')-$PR-review"
REVIEWED="$STATE/.reviewed"
mkdir -p "$REVIEWED" 2>/dev/null || true
REPLAYED="$REVIEWED/$RID.$HEAD.replayed"

if [ -e "$REPLAYED" ] && [ "$FORCE" -ne 1 ]; then
  printf 'pr-replay: %s at %s was already replayed once (%s) — not spinning; use --force to replay again\n' \
    "$REPO#$PR" "${HEAD:0:12}" "$(head -1 "$REPLAYED" 2>/dev/null || echo replayed)"
  exit 0
fi

# 1 · the claim is let go (a release of a free claim is a clean no-op; only its holder's seat can release)
CLAIM="$ROOT/bin/agents/claim.sh"
if [ -x "$CLAIM" ]; then
  if ! out="$(bash "$CLAIM" release "pr:$SLUG#$PR" --role judge 2>&1)"; then
    printf 'pr-replay: the judge claim could not be released — %s\n' "$(printf '%s' "$out" | tail -1)" >&2
  else
    printf 'pr-replay: judge claim released for pr:%s#%s\n' "$SLUG" "$PR"
  fi
fi

# 2 · a voided verdict is moved aside (never deleted), so a fresh judge's verdict can be read
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
for f in "$REVIEWED/$RID.$HEAD.acted" "$REVIEWED/$RID.$HEAD.said-void" "$REVIEWED/$RID.$HEAD.held" "$REVIEWED/$RID.$HEAD.woke-author"; do
  [ -e "$f" ] || continue
  if [ "$f" = "$REVIEWED/$RID.$HEAD.acted" ] && ! head -c 5 "$f" 2>/dev/null | grep -q '^void:'; then
    continue
  fi
  mv "$f" "$f.aside-$stamp" 2>/dev/null || true
  printf 'pr-replay: moved %s aside\n' "$(basename "$f")"
done

# 3 · re-seat the judge once through the spine
SPINE="${YMIR_REPLAY_SPINE:-$ROOT/bin/agents/eindri-review-spawn.sh}"
if [ ! -x "$SPINE" ] && [ ! -r "$SPINE" ]; then
  printf 'pr-replay: the review spine is missing at %s\n' "$SPINE" >&2
  exit 1
fi
if out="$(YMIR_AUTO_REVIEW=on timeout 300 bash "$SPINE" --pr "$URL" --project "$PROJECT" --force 2>&1)"; then
  printf '%s\n' "$out" | tail -3
  printf '%s replayed %s#%s at %s (claim released, void cleared, judge re-seated)\n' \
    "$(date -u +%FT%TZ)" "$REPO" "$PR" "${HEAD:0:12}" >"$REPLAYED"
  printf 'pr-replay: re-seated the judge for %s#%s at %s\n' "$REPO" "$PR" "${HEAD:0:12}"
  exit 0
fi
printf 'pr-replay: the spine refused to seat the judge for %s#%s — %s\n' "$REPO" "$PR" "$(printf '%s' "$out" | tail -1)" >&2
exit 1
