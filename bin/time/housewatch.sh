#!/usr/bin/env bash
# housewatch.sh — the quiet parts of the house, checked on a timer so they cannot go quiet.
#
# Four surfaces that fail silently today: the model rail, the MCP gateway, the well bridge, and
# the hound's own heartbeat. None of them has a listener; each has a port. A failure is a HIGH
# through Hófvarpnir, keyed per surface per hour, so a flapping service says one thing, not sixty.
#
# The fifth (2026-10-23) is the VOICE: kokoro is idle-lowered on purpose, so being down is not a
# fault by itself — being down while the TTS lease is held is. That distinction is the whole reason
# a voice note came back as text for seven hours while every unit looked healthy.
#
#   bin/time/housewatch.sh [--dry-run] [--quiet] [--report]
#   --report (the timer's run): a surface that is down is its own notice, so the run itself exits 0
#
# Exit: 0 every surface answered (or was deliberately skipped) · 1 one did not.
set -u
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
ymir_home_root HOME_R 2>/dev/null || true
[ -n "${HOME_R:-}" ] || { printf 'error: the home is unresolved\n' >&2; exit 1; }

DRY=0; REPORT=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --report) REPORT=1 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --version|-v) printf '%s\n' "$VERSION"; exit 0 ;;
  esac
done

DOOR="$ROOT/bin/notify/send.sh"
fails=0; checked=0
printf 'housewatch{surface,state,note}:\n'
STATE_A="$HOME_R/state/alarms"; mkdir -p "$STATE_A" 2>/dev/null || true
DOWN_AFTER="${YMIR_DOWN_AFTER_S:-300}"

say() {  # <surface> <severity> <message>
  [ "$DRY" = 1 ] && { printf '  "%s","would-say %s","%s"\n' "$1" "$2" "$3"; return; }
  # The key is the surface and nothing else (2026-11-21): the hotline holds it to one line an hour and
  # counts the repeats. An hour stamp in the key is a number that changes, and a key that changes is no key.
  bash "$DOOR" --source ward --severity "$2" --message "$3" \
    --key "housewatch:$1" >/dev/null 2>&1 || true
}

# A service is paged only when it has been down for five minutes (plan 430): before that the line waits in
# the digest, so a restart of a few seconds wakes nobody.
down() {  # <surface> <message>
  local f="$STATE_A/down-$1" since now
  now="$(date +%s)"
  [ "$DRY" = 1 ] && { say "$1" HIGH "$2"; return; }
  since="$(cat "$f" 2>/dev/null)"
  case "$since" in ''|*[!0-9]*) since="$now"; printf '%s\n' "$now" >"$f" ;; esac
  if [ $((now - since)) -ge "$DOWN_AFTER" ]; then
    bash "$DOOR" --source ward --severity HIGH --message "$2 (down $(( (now - since) / 60 )) min)" --key "down:$1" >/dev/null 2>&1 || true
  else
    say "$1" HIGH "$2"
  fi
}
up() { rm -f "$STATE_A/down-$1" 2>/dev/null || true; }

# ── the rail: does it answer its own catalogue? ────────────────────────────────
KEY="$(python3 -c "
import json,os
try: print(json.load(open(os.path.expanduser('~/.pi/agent/auth.json')))['llama-swap']['key'])
except Exception: print('')" 2>/dev/null)"
checked=$((checked + 1))
if [ -z "$KEY" ]; then
  printf '  "rail","SKIP","no llama-swap key in the pi registry"\n'
elif curl -s -m 8 -o /dev/null -H "Authorization: Bearer $KEY" http://127.0.0.1:8080/v1/models; then
  printf '  "rail","ok","answers"\n'; up rail
else
  printf '  "rail","FAIL","no answer on :8080"\n'; fails=$((fails + 1))
  down rail "the model rail is not answering on :8080"
fi

# ── the MCP gateway (the body's one record door) ──────────────────────────────
checked=$((checked + 1))
if curl -s -m 5 -o /dev/null http://127.0.0.1:8316/mcp/well 2>/dev/null \
   || (exec 3<>/dev/tcp/127.0.0.1/8316) 2>/dev/null; then
  printf '  "mcp-gateway","ok","listening on :8316"\n'; up mcp
else
  printf '  "mcp-gateway","FAIL","nothing on :8316"\n'; fails=$((fails + 1))
  down mcp "the MCP gateway is dark on :8316 — every record door is shut"
fi

# ── the well bridge ───────────────────────────────────────────────────────────
checked=$((checked + 1))
if curl -s -m 5 -o /dev/null http://127.0.0.1:4602/health 2>/dev/null \
   || (exec 3<>/dev/tcp/127.0.0.1/4602) 2>/dev/null; then
  printf '  "well","ok","the bridge answers on :4602"\n'; up well
else
  printf '  "well","FAIL","nothing on :4602"\n'; fails=$((fails + 1))
  down well "the well bridge is down on :4602 — recall and observation are blind"
fi

# ── the voice: idle-lowered is by design; dark under a fresh lease is a fault ────────────────
checked=$((checked + 1))
LEASE="$HOME/.local/share/skirnir/tts.lease"
LEASE_TTL="${SKIRNIR_TTS_LEASE_TTL:-900}"
if (exec 3<>/dev/tcp/127.0.0.1/8765) 2>/dev/null; then
  printf '  "voice","ok","kokoro answers on :8765"\n'; up voice
elif [ -f "$LEASE" ] && [ $(( $(date +%s) - $(date -r "$LEASE" +%s) )) -lt "$LEASE_TTL" ]; then
  printf '  "voice","FAIL","dark under a fresh TTS lease — a voice note would come back as text"\n'
  fails=$((fails + 1))
  down voice "kokoro is down while the TTS lease is held — the mouth cannot speak"
else
  printf '  "voice","ok","idle-lowered, as designed (no fresh lease)"\n'
fi

# ── Skírnir: a mouth that stopped answering must be visible, not discovered ───
checked=$((checked + 1))
ABEAT="$HOME_R/state/assistant/telegram.heartbeat"
# The heartbeat lives in the SHARED home, so it is not a local fact (plan 203 §19): a seat
# where the assistant does not run reads another seat's beat as its own, or an absent beat as
# "not yet", and both are wrong. Measured 2026-11-06: no skirnir unit on this seat, none on the
# heart, no beat in the home — and the alarm still repeated in the ledger. Ask first whether the
# mouth is OURS: a local unit or a local process is the only evidence of that.
# A unit file is the evidence; `pgrep -f skirnir` was no good here, because the shell that runs
# this check carries the word in its own command line and matched itself.
if ! systemctl --user list-unit-files 2>/dev/null | grep -q '^skirnir[.]service'; then
  printf '  "assistant","SKIP","the assistant is DECLARED (systems/skirnir/, not retired) and not connected on this seat - a beat in the shared home is another seat'"'"'s fact"\n'
elif [ ! -f "$ABEAT" ]; then
  printf '  "assistant","SKIP","no heartbeat file yet — the service has not run here"\n'
else
  aage=$(( $(date +%s) - $(date -r "$ABEAT" +%s) ))
  if [ "$aage" -lt 600 ]; then
    printf '  "assistant","ok","last poll %ss ago"\n' "$aage"
  else
    printf '  "assistant","FAIL","silent for %ss"\n' "$aage"; fails=$((fails + 1))
    say assistant HIGH "Skírnir has not polled Telegram for ${aage}s — he may be deaf"
  fi
fi

# ── the hound's heartbeat: a silent watcher is a finding ──────────────────────
# the hound runs as root: its state lives beside its findings, not in the user's home
BEAT="/var/log/ymir/garmr/state/hound.heartbeat"
[ -f "$BEAT" ] || BEAT="$HOME_R/state/garmr/hound.heartbeat"
checked=$((checked + 1))
if [ -f "$BEAT" ]; then
  age=$(( $(date +%s) - $(date -r "$BEAT" +%s) ))
  if [ "$age" -le 600 ]; then
    printf '  "hound","ok","heartbeat %ss old"\n' "$age"
  elif [ -f "$HOME_R/state/garmr/PAUSED" ]; then
    printf '  "hound","SKIP","paused by root"\n'
  else
    printf '  "hound","FAIL","heartbeat %ss old"\n' "$age"; fails=$((fails + 1))
    say hound CRITICAL "the hound is silent (heartbeat ${age}s old) — the guardian is not guarding"
  fi
else
  printf '  "hound","SKIP","no heartbeat yet"\n'
fi

# ── the services this machine's table names (the arm's door, the gate, the room): a port each ──
while IFS=' ' read -r name port; do
  [ -n "$name" ] && [ -n "$port" ] || continue
  checked=$((checked + 1))
  if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
    printf '  "%s","ok","listening on :%s"\n' "$name" "$port"; up "$name"
  else
    printf '  "%s","FAIL","nothing on :%s"\n' "$name" "$port"; fails=$((fails + 1))
    down "$name" "$name is down on :$port"
  fi
done < <(python3 - "$HOME_R/config/alarm-tiers.yaml" "$(hostname -s | tr 'A-Z' 'a-z')" <<'PY' 2>/dev/null
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])) or {}
own = ((doc.get("machines") or {}).get(sys.argv[2]) or {})
for s in own.get("services") or []:
    print(s["name"], int(s["port"]))
PY
)

# ── what stops the house without a word (plan 430) ───────────────────────────
while IFS=$'\t' read -r key message; do
  [ -n "$key" ] || continue
  checked=$((checked + 1)); fails=$((fails + 1))
  printf '  "%s","FAIL","%s"\n' "${key%%:*}" "${message//\"/\'}"
  [ "$DRY" = 1 ] || bash "$DOOR" --source ward --severity HIGH --key "$key" --message "$message" >/dev/null 2>&1 || true
done < <([ "$DRY" = 1 ] && export QUIET_DISK_FREE_GIB=999999; python3 "$ROOT/bin/ward/house_quiet.py" --home "$HOME_R")

# ── the morning digest (plan 430): once a day from 07:30, one report and one wake per machine ──
# Here rather than in the home's schedule: this timer runs on every machine and ships with the digest itself.
MARK="$STATE_A/digest-posted-$(date +%F)"
if [ "$DRY" = 0 ] && [ ! -e "$MARK" ] && [ "$(date +%H%M)" -ge "${YMIR_DIGEST_AT:-0730}" ]; then
  : >"$MARK"
  bash "$ROOT/bin/notify/digest.sh" post >/dev/null 2>&1 || { rm -f "$MARK"; printf '  "digest","FAIL","not posted: bin/notify/digest.sh"\n'; fails=$((fails + 1)); }
fi

# ── the disk and the containers (plan 337): one probe, two rows ──────────────
for part in disk containers; do
  checked=$((checked + 1))
  found="$(python3 "$ROOT/bin/ward/house_probe.py" --only "$part" --json 2>/dev/null)"
  note="$(printf '%s' "${found:-[]}" | python3 -c '
import json, sys
bad = [r for r in json.load(sys.stdin) if r["severity"] != "INFO"]
print("; ".join("%s %s" % (r["kind"], r["target"]) for r in bad[:4]).replace(chr(34), chr(39)))' 2>/dev/null)"
  if [ -z "$found" ]; then
    printf '  "%s","SKIP","the house probe did not answer"\n' "$part"
  elif [ -z "$note" ]; then
    printf '  "%s","ok","nothing found"\n' "$part"
  else
    printf '  "%s","FAIL","%s"\n' "$part" "$note"; fails=$((fails + 1))
    say "$part" HIGH "the house's $part need a look: $note"
  fi
done

printf 'housewatch{checked,failed}:"%s","%s"\n' "$checked" "$fails"
[ "$fails" -eq 0 ] || [ "$REPORT" = 1 ] || exit 1
