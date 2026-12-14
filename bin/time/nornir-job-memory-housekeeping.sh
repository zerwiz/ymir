#!/usr/bin/env bash
# nornir-job-memory-housekeeping.sh - Muninn, the raven of memory.
#
# Nightly engram/memory housekeeping. Muninn (memory) remembers and prunes.
# This job:
#   1. reports the state of the engram/vector store (decay/compress are the
#      engine's job; when no engine is wired it says so, it does not fake it);
#   2. snapshots the memory trees to a compressed backup FIRST;
#   3. only then, and only when explicitly enabled, prunes ephemeral files.
#
# Safety law: never destructive without a backup. If the backup cannot be
# written, no file is removed and the failure is reported plainly.
#
# Environment:
#   BROKK_HOME, BROKK_STATE_OVERRIDE
#   BROKK_BACKUP_DIR     backup target (default $BROKK_HOME/state/backups)
#   BROKK_MEMORY_ROOTS   colon-separated roots (defaults below)
#   BROKK_MIMIR_DB       vector/engram db path to inspect
#   BROKK_MEMORY_PRUNE   set 1 to enable pruning after a successful backup
#   BROKK_MEMORY_PRUNE_DAYS  age threshold for pruning (default 7)
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-memory-housekeeping.sh - Muninn, the raven of memory.'; exit 0 ;; esac; fi
set -u
# The ONE resolver (Rule 07): env -> the recorded choice -> the one default.
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _yc in "${ROOT:-}/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)/bin/vault/hoard-lib.sh" \
             "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/hoard-lib.sh"; do
    [ -n "$_yc" ] && [ -r "$_yc" ] && { . "$_yc"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _yc
fi
if [ -z "${YMIR_HOME:-}" ] && command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${BROKK_ROOT_OVERRIDE:-$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)}"
BROKK_HOME="${BROKK_HOME:-$ROOT}"
STATE="${BROKK_STATE_OVERRIDE:-}"
# The job's state is the home's (2026-12-14): run from the pin with no override, BROKK_HOME is the release and its
# state/ a frozen scratch. Override → the home's state (bin/vault/hoard-lib.sh) → the tree's.
if [ -z "$STATE" ] && ! declare -f hoard_state_dir >/dev/null 2>&1 && [ -r "$ROOT/bin/vault/hoard-lib.sh" ]; then
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
fi
if [ -z "$STATE" ] && declare -f hoard_state_dir >/dev/null 2>&1; then hoard_state_dir STATE 2>/dev/null || STATE=""; fi
STATE="${STATE:-$BROKK_HOME/state}"
DATA="${BROKK_DATA_OVERRIDE:-$BROKK_HOME/data}"
# shellcheck source=bin/records/runes-append.sh
. "$SCRIPT_DIR/../records/runes-append.sh"

REALM="${BROKK_REALM:-}"
if [ -z "$REALM" ] && [ -r "$DATA/realm.md" ]; then
  REALM=$(head -n 1 "$DATA/realm.md" 2>/dev/null | tr -d '[:space:]')
fi
REALM="${REALM:-}"
# Never assume the company's slug: resolve the operator's realm neutrally.
if [ -z "$REALM" ]; then . "$SCRIPT_DIR/../skuld/realm-lib.sh"; ymir_active_realm "$ROOT" REALM; fi

BACKUP_DIR="${BROKK_BACKUP_DIR:-$STATE/backups}"
if [ -n "${BROKK_MEMORY_ROOTS:-}" ]; then
  ROOTS="$BROKK_MEMORY_ROOTS"
else
  ROOTS="$BROKK_HOME/.agents/memory:${YMIR_HOME}/hodd/memory:${YMIR_HOME}/svartalfaheim/$REALM/workspace/memory"
fi
MIMIR_DB="${BROKK_MIMIR_DB:-$BROKK_HOME/.agents/memory/mimirsbrunn.db}"
PRUNE_DAYS="${BROKK_MEMORY_PRUNE_DAYS:-7}"
TODAY=$(date +%Y-%m-%d)
STAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)

printf 'MUNINN HOUSEKEEPING - %s\n' "$STAMP"

# ---- 1. Engram / vector store state --------------------------------------
if [ -r "$MIMIR_DB" ]; then
  size=$(stat -c '%s' "$MIMIR_DB" 2>/dev/null || printf 0)
  mtime=$(stat -c '%y' "$MIMIR_DB" 2>/dev/null | cut -d'.' -f1)
  printf 'engram: present db=%s size=%sB mtime=%s\n' "$MIMIR_DB" "$size" "$mtime"
  printf 'engram: decay skipped (no vector engine wired); compress handled by engine, not this job\n'
else
  printf 'engram: ABSENT (%s) — decay/compress skipped, nothing to age\n' "$MIMIR_DB"
fi

# ---- 2. Backup (required before any prune) -------------------------------
backup_ok=0
backup_file=""
if ! mkdir -p "$BACKUP_DIR" 2>/dev/null; then
  printf 'backup: FAILED — cannot create backup target %s; no pruning performed\n' "$BACKUP_DIR"
else
  existing=""
  IFS=':' read -r -a roots_arr <<<"$ROOTS"
  for r in "${roots_arr[@]}"; do
    [ -n "$r" ] || continue
    case "$r" in
      "$BROKK_HOME"/*) rel=${r#"$BROKK_HOME"/}; [ -e "$BROKK_HOME/$rel" ] && existing="$existing $rel" ;;
      *) [ -e "$r" ] && existing="$existing $r" ;;
    esac
  done
  if [ -z "$existing" ]; then
    printf 'backup: no memory roots exist yet (%s) — nothing to snapshot\n' "$ROOTS"
  else
    backup_file="$BACKUP_DIR/memory-$TODAY.tar.gz"
    tmp_backup="$backup_file.tmp.$$"
    # Archive relative paths so a restore is home-relative.
    if tar -czf "$tmp_backup" -C "$BROKK_HOME" $existing 2>/dev/null; then
      mv "$tmp_backup" "$backup_file"
      backup_ok=1
      printf 'backup: wrote %s (%s bytes) from:%s\n' "$backup_file" "$(wc -c <"$backup_file" | tr -d '[:space:]')" "$existing"
    else
      rm -f "$tmp_backup"
      printf 'backup: FAILED to archive memory roots; no pruning performed\n'
    fi
  fi
fi

# ---- 3. Grading (continuous forgetting — plan 136) ----------------------
# Muninn prunes: nýr · eldri · forn · safn, by recency and access frequency. This is
# the CONTINUOUS pass, run nightly, and it is the opposite of a tidy-up — decay
# rescored, exact duplicates annotated void against the copy that stands, expired
# retention archived, and a document that DECLARES a successor moved to
# hodd/reference/ with why it went. Nothing is deleted and the episode count is
# checked: a run that lowers it is a failure (Rule 20), reported, never hidden.
#
# It rides the backup above: annotations are harmless without one, but a document
# MOVE is only attempted after the memory trees were archived, so `--apply` is
# passed only when the backup succeeded. Disable with BROKK_WELL_GRADE=0.
WELL_STORE="${ENGRAM_DB:-${YMIR_HOME}/hodd/memory/kaia.engram}"
if [ "${BROKK_WELL_GRADE:-1}" = "1" ] && [ -x "$SCRIPT_DIR/../records/mimir.sh" ]; then
  if [ "$backup_ok" = "1" ]; then
    grade_out="$(ENGRAM_DB="$WELL_STORE" "$SCRIPT_DIR/../records/mimir.sh" grade --apply 2>&1)"; grade_rc=$?
  else
    grade_out="$(ENGRAM_DB="$WELL_STORE" "$SCRIPT_DIR/../records/mimir.sh" grade 2>&1)"; grade_rc=$?
    printf 'grading: report only — the backup did not succeed, so nothing was annotated\n'
  fi
  printf '%s\n' "$grade_out" | sed -n '1,12p'
  printf 'grading: rc=%s store=%s\n' "$grade_rc" "$WELL_STORE"
else
  printf 'grading: skipped (BROKK_WELL_GRADE=%s)\n' "${BROKK_WELL_GRADE:-1}"
fi

# ---- 4. Prune (opt-in, backup-gated, never runes/masterplan) -------------
pruned=0
if [ "${BROKK_MEMORY_PRUNE:-0}" = "1" ]; then
  if [ "$backup_ok" != "1" ]; then
    printf 'prune: skipped — backup did not succeed\n'
  else
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      rm -f "$f" && { pruned=$((pruned + 1)); printf 'prune: removed %s\n' "$f"; }
    done <<EOF
$(find "$STATE" -maxdepth 1 \( -name '*.tmp' -o -name '*.tmp.*' -o -name '.brief-*.tmp*' \) -mtime +"$PRUNE_DAYS" 2>/dev/null)
EOF
    printf 'prune: removed %s ephemeral file(s) older than %s days\n' "$pruned" "$PRUNE_DAYS"
  fi
else
  printf 'prune: disabled (set BROKK_MEMORY_PRUNE=1 to enable), backup retained\n'
fi

summary="engram=$([ -r "$MIMIR_DB" ] && printf present || printf absent) backup=$([ "$backup_ok" = "1" ] && printf "$backup_file" || printf failed) pruned=$pruned"
printf 'muninn: %s\n' "$summary"
runes_append "muninn" "memory.housekeeping" --realm "$REALM" --message "$summary" >/dev/null 2>&1 || printf 'muninn: rune append failed (non-fatal)\n'
