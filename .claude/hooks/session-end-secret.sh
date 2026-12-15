#!/usr/bin/env bash
# session-end-secret.sh — Claude Code `SessionEnd` hook (plan 440 item 1): scan the transcript and
# recent scratch files through secret-guard --session-scan. It never prints a secret value; a hit is
# appended to the seat's secret-scan log and said on stderr. It never blocks the session end.
input="$(cat 2>/dev/null)"
root=""
for r in "${YMIR_ROOT:-}" "$HOME/ymir-runtime" "$HOME/ymir"; do
  [ -n "$r" ] && [ -r "$r/bin/gates/guards/secret-guard.sh" ] && { root="$r"; break; }
done
[ -n "$root" ] || exit 0

transcript="$(printf '%s' "$input" | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print(d.get("transcript_path") or "")
except Exception:
    print("")
' 2>/dev/null)"
state="${YMIR_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir}"
mkdir -p "$state" 2>/dev/null || true
args=(--since-min "${YMIR_SESSION_SCAN_MIN:-180}" --scratch-dir "${TMPDIR:-/tmp}")
[ -n "$transcript" ] && args+=(--transcript-file "$transcript")
out="$(bash "$root/bin/gates/guards/secret-guard.sh" --session-scan "${args[@]}" 2>&1)" && exit 0
{
  printf '## %s session-end secret scan\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '%s\n' "$out"
} >>"$state/secret-scan.log" 2>/dev/null || true
printf '%s\n' "$out" >&2
exit 0
