#!/usr/bin/env bash
# kokoro-idle-stop.sh — lower the TTS server when the CARD is idle, never while a session is live.
#
# Seat it:  install -Dm755 tools/systemd/kokoro-idle-stop.sh ~/.local/bin/kokoro-idle-stop.sh
#           (kokoro-idle-stop.timer runs it every minute; the unit is kokoro-idle-stop.service)
#
# WHY THIS EXISTS (2026-10-23): the unit used to stop the server when `now - kokoro-last-use > 300 s`,
# and nothing touched that stamp — so a healthy server was TERMed five minutes after every start, and
# every voice in the house (Telegram voice notes, the meeting mouth, F11) went silent with no error.
#
# Three guards now, any of which keeps it up:
#   1. the ordinary stamp ($RUNTIME_DIR/kokoro-last-use) — touched by EVERY synthesis;
#   2. Skírnir's LEASE ($HOME/.local/share/skirnir/tts.lease) — held while he is in a call or a
#      conversation, refreshed by the seat and by the talk loop, valid for 15 minutes;
#   3. the Rödd SESSION lease ($RUNTIME_DIR/ymir-voice-session.lease) — beaten by the voice gate every 10 s while ANY
#      Rödd window is open, here or on a seat that forwards to this one (2026-12-15: the card was lowered at 07:43
#      and the engine at 13:30 under a live call, because "recent requests" is not "a session"). Valid for 90 s.
# A meeting with long silences therefore keeps its voice; an idle desktop still gets its GPU back.
set -u
RUNTIME="${RUNTIME_DIR:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}}"
STAMP="$RUNTIME/kokoro-last-use"
LEASE="${SKIRNIR_TTS_LEASE:-$HOME/.local/share/skirnir/tts.lease}"
SESSION="${YMIR_VOICE_SESSION_LEASE:-$RUNTIME/ymir-voice-session.lease}"
IDLE="${KOKORO_IDLE_SECONDS:-300}"
LEASE_TTL="${SKIRNIR_TTS_LEASE_TTL:-900}"
SESSION_TTL="${YMIR_VOICE_SESSION_TTL:-90}"
now=$(date +%s)
newest=0
for f in "$STAMP" "$LEASE"; do
  [ -f "$f" ] || continue
  t=$(stat -c %Y "$f" 2>/dev/null || echo 0)
  [ "${t:-0}" -gt "$newest" ] && newest="$t"
done
started=$(date -d "$(systemctl --user show -p ActiveEnterTimestamp --value kokoro-serve.service 2>/dev/null)" +%s 2>/dev/null || echo 0)
[ "${started:-0}" -gt "$newest" ] && newest="$started"
[ "$newest" -gt 0 ] || exit 0
if [ -f "$LEASE" ] && [ $(( now - $(stat -c %Y "$LEASE" 2>/dev/null || echo 0) )) -lt "$LEASE_TTL" ]; then
  exit 0                                   # Skírnir holds the card
fi
if [ -f "$SESSION" ] && [ $(( now - $(stat -c %Y "$SESSION" 2>/dev/null || echo 0) )) -lt "$SESSION_TTL" ]; then
  exit 0                                   # a Rödd window is open: the session is live
fi
[ $(( now - newest )) -gt "$IDLE" ] || exit 0
# STOP A LOWERED SERVER ONCE, not every minute (plan 242): only act when the unit is actually up.
if ! systemctl --user is-active --quiet kokoro-serve.service; then
  exit 0
fi
systemctl --user stop kokoro-serve.service
printf 'kokoro-idle-stop: lowered the server after %ss idle\n' "$(( now - newest ))" >&2
