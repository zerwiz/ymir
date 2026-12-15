#!/usr/bin/env bash
# backup.sh — his ledger must survive this disk.
#
#   bin/assistant/backup.sh [--keep N] [--commit] [--push]
#
# `state/` is gitignored, so `assistant.db` — every question anyone asked him, every refusal,
# every answer — is the ONE artifact in this house that dies with the hardware (measured 2026-10-22:
# 372 turns in a day, no copy anywhere). This snapshots the ledger and its policy files into
# `state/saves/assistant/<seat>/<date>/` and prunes old snapshots. Plan 442 (P-0197) moved the
# snapshot shelf out of the record: runtime snapshots never live under hodd/saves/assistant/.
# `--commit` and `--push` are accepted for old callers and do nothing to the home: a state
# shelf is runtime, never the record.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The repo root, found by walking up to the tree that holds .pi and RULES — never counted in
# "../", because this shelf was moved once (bin/assistant/ -> systems/skirnir/, plan 149) and
# 25 scripts kept the old depth, so every $ROOT/bin/... pointed into systems/ instead (2026-11-02).
ROOT="$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)"
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
ymir_home_root HOME_R 2>/dev/null || true
[ -n "${HOME_R:-}" ] || { printf 'backup: the hoard is unresolved\n' >&2; exit 2; }
KEEP=7; COMMIT=0; PUSH=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keep) KEEP="${2:-7}"; shift 2 ;;
    --commit) COMMIT=1; shift ;;
    --push) COMMIT=1; PUSH=1; shift ;;
    *) shift ;;
  esac
done
STATE="$HOME_R/state/assistant"
# plan 275 (2026-11-12): one folder per MACHINE — the home is shared, and two seats writing the same
# snapshot overwrote each other's files (one seat's 56 asks against another's 6).
# plan 442 (P-0197): the snapshot lives on the state shelf, never inside the record.
SEAT="$(hostname -s 2>/dev/null || echo seat)"
DEST="$HOME_R/state/saves/assistant/$SEAT/$(date +%Y-%m-%d)"
mkdir -p "$DEST" || exit 3
copied=0
for f in assistant.db asks.json digest.jsonl pending-ask.json; do
  [ -f "$STATE/$f" ] || continue
  if command -v sqlite3 >/dev/null 2>&1 && [ "$f" = "assistant.db" ]; then
    sqlite3 "$STATE/$f" ".backup '$DEST/$f'" 2>/dev/null && copied=$((copied+1)) || cp -f "$STATE/$f" "$DEST/$f"
  else
    cp -f "$STATE/$f" "$DEST/$f" && copied=$((copied+1))
  fi
done
[ -d "$HOME_R/hodd/identity/assistant" ] && cp -a "$HOME_R/hodd/identity/assistant/." "$DEST/identity/" 2>/dev/null
# rotate
ls -1d "$HOME_R/state/saves/assistant/$SEAT/"*/ 2>/dev/null | sort | head -n -"$KEEP" | while read -r old; do
  rm -rf "$old"
done
printf 'backup[1]{files,dir,kept}:\n  "%s","%s","%s"\n' "$copied" "$DEST" "$KEEP"
if [ "$COMMIT" -eq 1 ]; then
  printf 'backup: state shelf (runtime, never committed to the home) — nothing to commit\n'
fi
exit 0
