#!/usr/bin/env bash
# meetings.sh — the one door to meetings: list them, read one, send a bot in, stop it, keep the transcript.
#
#   meetings.sh list [--sync]                 the records, newest first, and whether the bot engine answers (JSON)
#   meetings.sh show <record-id>              one record with its transcript, live lines while the bot is in (JSON)
#   meetings.sh send <meeting-url> [--title T] [--workspace work|personal] [--classification internal|confidential|restricted|private]
#   meetings.sh stop <record-id>              take the bot out, then keep the transcript
#   meetings.sh sync                          keep the transcript of every bot meeting that has ended
#
# One record: Snotra's (<home>/life/meetings/). The bot goes in through snotra-bot.sh.
# This machine's engine: VEXA_API_URL and VEXA_API_KEY, else VEXA_API_URL and VEXA_KEY_NAME (the key's
# NAME in the vault) from VEXA_MACHINE_ENV (default ${XDG_CONFIG_HOME:-~/.config}/ymir/vexa.env).
# Engine on another machine: VEXA_MACHINE=<its fleet SSH name> there instead; the door then runs itself
# on that machine over SSH (the engine stays on its loopback).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
. "$ROOT/bin/gates/loud-stop.sh" meetings snotra
case "${1-}" in
  -h|--help) awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}"; exit 0 ;;
  list|show|send|stop|sync) ;;
  *) awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
esac

conf="${VEXA_MACHINE_ENV:-${XDG_CONFIG_HOME:-$HOME/.config}/ymir/vexa.env}"
setting() { [ -r "$conf" ] && sed -n "s/^$1=//p" "$conf" | head -1 || true; }
machine="${VEXA_MACHINE-$(setting VEXA_MACHINE)}"   # set but empty: run here
if [ -n "$machine" ]; then
  [[ "$machine" =~ ^[A-Za-z0-9_][A-Za-z0-9._@-]*$ ]] || { echo "meetings: VEXA_MACHINE is not a machine name" >&2; exit 2; }
  rc=0
  ssh -o BatchMode=yes -o ConnectTimeout=8 "$machine" \
    "VEXA_MACHINE= bash \"\$HOME/ymir-runtime/systems/snotra/services/vexa/meetings.sh\" $(printf '%q ' "$@")" || rc=$?
  [ "$rc" != 255 ] || { echo "meetings: the machine that runs the meeting engine does not answer" >&2; rc=1; }
  exit "$rc"
fi
VEXA_API_URL="${VEXA_API_URL:-$(setting VEXA_API_URL)}"
if [ -z "${VEXA_API_KEY:-}" ]; then
  key_name="${VEXA_KEY_NAME:-$(setting VEXA_KEY_NAME)}"
  [ -z "$key_name" ] || VEXA_API_KEY="$(bash "$ROOT/bin/vault/hodd.sh" get secrets/platform.env "$key_name" 2>/dev/null || true)"
fi
. "$ROOT/bin/vault/hoard-lib.sh"
ymir_home_root YMIR_HOME
export YMIR_HOME VEXA_API_URL VEXA_API_KEY="${VEXA_API_KEY:-}"
export MEETINGS_DIR="$(hoard_life)/meetings"
export SNOTRA_ROOT="$ROOT"
rc=0
python3 "$ROOT/systems/snotra/services/vexa/meetings.py" "$@" || rc=$?   # exit 1 is an answer, said on stderr
exit "$rc"
