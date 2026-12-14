#!/usr/bin/env bash
# nornir-job-gna-mail.sh — the desk's own clock: import, then prove the desk answers.
#
#   nornir-job-gna-mail.sh [import]      the scheduled act (default)
#   nornir-job-gna-mail.sh poll          the fast look (row: @heart @every:1): import only what is new, quiet when
#                                        nothing is; no read sync, address check or Rune unless mail arrived
#   nornir-job-gna-mail.sh --check       health only, no import (for a gate or a hand)
#   nornir-job-gna-mail.sh --dry-run     read the mailbox, write nothing, print the counts
#
# GNA_DAYS is an OVERRIDE for a backfill, nothing else: the importer keeps a high-water
# mark per account and asks the server for everything since it, so a run after downtime
# reads the whole gap. GNA_RUN_INTERVAL_HOURS (default 24) is the width a silence must
# exceed before this run calls it blindness and names it.
#
# A Nornir job starts, does one thing, writes its record and exits. It never owns
# state. The one law it carries: ABSENCE IS A FAILURE, NOT AN EMPTY LIST — an
# unreadable mailbox or a desk that does not answer is reported as such, in Runes
# and on stdout, and never rendered as "no mail".
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-gna-mail.sh — the desk'"'"'s own clock: import, then prove the desk answers.'; exit 0 ;; esac; fi
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# gna_import.py defaults to ~/ymir; this tree may live elsewhere. The importer
# reads the tree's vault door by this path, so pass the real checkout.
export YMIR_TREE="${YMIR_TREE:-$ROOT}"
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
ymir_home_root HOME_R 2>/dev/null || true
MAIL_DIR="$HOME_R/hodd/memory/mail"
STATE="${BROKK_MACHINE_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/ymir}"
DESK_URL="${GNA_DESK_URL:-http://127.0.0.1:8494}"
TOKEN_FILE="$HOME_R/state/gna-desk.token"
RUNES="$ROOT/bin/records/runes-append.sh"

MODE="${1:-import}"
DAYS="${GNA_DAYS:-}"
INTERVAL_HOURS="${GNA_RUN_INTERVAL_HOURS:-24}"
LAST_RUN="$HOME_R/state/gna-mail-last-run.json"
IMPORTER="$ROOT/bin/mail/gna_import.py"

say() { printf 'gna-mail[%s] %s\n' "$MODE" "$*"; }

# One resolver, no guessed home (Rule 07): hoard-lib owns the record and the one
# documented default. If it cannot name the home, this job refuses — a job that
# invents a path writes to a store nobody reads.
if [ -z "${HOME_R:-}" ]; then
  say "FAIL the home is unresolved (bin/vault/hoard-lib.sh) — refusing to guess a path"
  exit 3
fi

# plan 290 §3 — the mail door is OUTWARD: this machine must name it (config/machines/<machine>/
# wardens.yaml), and a job whose clock reached the wrong box refuses instead of acting. `--check`
# and `--dry-run` only read, so they answer without the gate.
if [ "$MODE" = "import" ] || [ "$MODE" = "poll" ]; then
  . "$ROOT/bin/forge/warden-lib.sh"
  warden_begin gna-mail || { say "FAIL this machine cannot be named from the fleet registry"; exit 1; }
  warden_require_door || exit "${WARDEN_RC_NOT_HERE:-78}"
  warden_require_identity || exit 3
fi

accounts() {
  python3 - "$MAIL_DIR/accounts.yaml" <<'PY' 2>/dev/null
import sys, yaml
try:
    rows = (yaml.safe_load(open(sys.argv[1])) or {}).get("accounts") or []
except Exception:
    sys.exit(0)
for row in rows:
    if isinstance(row, dict) and row.get("id"):
        print(row["id"])
PY
}

addresses() {
  # The register of addresses the house uses (plan 116 §15.3.1). A desk that reads an
  # inbox nobody can mail is an empty page with a confident face: this line says so
  # every round, and NEVER fails the import — an undeliverable inbound address is a
  # DNS/console fault, not a reason to stop reading the mail that does arrive.
  local out rc
  [ -x "$ROOT/bin/mail/addresses.sh" ] || return 0
  out="$("$ROOT/bin/mail/addresses.sh" --check 2>&1)"; rc=$?
  case "$rc" in
    0) return 0 ;;
    1) say "WARN an address the house uses cannot receive (addresses.sh --check rc=1):"
       printf '%s\n' "$out" | sed -n 's/^  undeliverable  /       undeliverable  /p; s/^  unmeasured     /       unmeasured     /p' ;;
    3) say "WARN no address is PROVEN deliverable yet (addresses.sh --check rc=3 — declared, never assumed):"
       printf '%s\n' "$out" | sed -n 's/^  unproven       /       unproven       /p' ;;
    *) say "WARN the address register could not be read (addresses.sh --check rc=$rc)"
       printf '%s\n' "$out" | tail -2 ;;
  esac
  printf '%s gna-mail WARN addresses rc=%s\n' "$(date -Is)" "$rc" >> "${STATE:-/tmp}/gna-mail.log" 2>/dev/null || true
  return 0
}

health() {
  local token out
  token="$(cat "$TOKEN_FILE" 2>/dev/null || true)"
  [ -n "$token" ] || { say 'FAIL the desk has no token — run: bash bin/mail/install.sh'; return 2; }
  out="$(curl -fsS -m 5 -H "Authorization: Bearer $token" "$DESK_URL/health" 2>/dev/null)" || {
    say "FAIL the desk did not answer at $DESK_URL — the gate will say so too"
    return 2
  }
  say "desk ${out}"
  return 0
}

if [ "$MODE" = "--check" ]; then
  addresses
  health; exit $?
fi

if [ ! -f "$MAIL_DIR/accounts.yaml" ]; then
  say "FAIL no scope file at $MAIL_DIR/accounts.yaml — the desk is unconfigured, not idle"
  mkdir -p "$STATE"
  printf '%s gna-mail FAIL no-scope-file\n' "$(date -Is)" >> "$STATE/gna-mail.log"
  exit 3
fi

ACCOUNTS="$(accounts)"
if [ -z "$ACCOUNTS" ]; then
  say "FAIL accounts.yaml holds no usable row — unreadable is not empty"
  mkdir -p "$STATE"
  printf '%s gna-mail FAIL no-accounts\n' "$(date -Is)" >> "$STATE/gna-mail.log"
  exit 3
fi

DRY=""
[ "$MODE" = "--dry-run" ] && DRY="--dry-run"

# ONE READER AT A TIME: the clock, the fast poll and "Check mail now" must not append the same letter twice. A poll that
# finds a reader at work leaves; the others wait for it.
if command -v flock >/dev/null 2>&1; then
  mkdir -p "$STATE"
  exec 9>"$STATE/gna-mail.lock"
  if [ "$MODE" = "poll" ]; then flock -n 9 || exit 0; else flock -w 240 9 || { say "FAIL another mail read holds the lock"; exit 1; }; fi
fi

store_size() { wc -c 2>/dev/null < "$MAIL_DIR/messages.jsonl" || echo 0; }

if [ "$MODE" = "poll" ]; then
  rc_total=0 n=0
  before="$(store_size)"
  # Measured BEFORE the read, as the full run does: the poll is the first job after an outage.
  gap_json="$(python3 "$IMPORTER" --gap-report --interval-hours "$INTERVAL_HOURS" 2>/dev/null)"
  case "$gap_json" in \{*) : ;; *) gap_json="" ;; esac
  while IFS= read -r account; do
    [ -n "$account" ] || continue
    n=$((n + 1))
    out="$(python3 "$IMPORTER" --account "$account" 2>&1)" || { rc_total=$?; printf '%s\n' "$out"; say "FAIL import failed for one account"; }
  done <<< "$ACCOUNTS"
  python3 "$IMPORTER" --record-run --rc "$rc_total" --accounts "$n" --gap "$gap_json" >/dev/null 2>&1 || say "WARN the last-run record could not be written"
  if [ "$rc_total" -ne 0 ]; then
    mkdir -p "$STATE"
    printf '%s gna-mail FAIL poll rc=%s\n' "$(date -Is)" "$rc_total" >> "$STATE/gna-mail.log"
  elif [ "$(store_size)" != "$before" ] && [ -x "$ROOT/bin/mail/gna_notify.py" ]; then
    "$ROOT/bin/mail/gna_notify.py" --nudge 2>&1 | sed 's/^/gna-mail[notify] /' || say "WARN the arm could not be told about new mail"
  fi
  exit "$rc_total"
fi

# THE GAP IS MEASURED BEFORE THE IMPORT. It is the span this run is about to read — how long
# the desk was blind — not the span after it has been closed. It is printed now, so the run
# NAMES it, and written into the last-run record, so the next notice can begin with it.
GAP_JSON="$(python3 "$IMPORTER" --gap-report --interval-hours "$INTERVAL_HOURS" 2>/dev/null)"
case "$GAP_JSON" in
  \{*) : ;;
  *) GAP_JSON="" ;;
esac
if [ -n "$GAP_JSON" ]; then
  GAP_LINE="$(printf '%s' "$GAP_JSON" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("line","") if d.get("exceeded") else "")' 2>/dev/null)"
  [ -n "$GAP_LINE" ] && say "GAP $GAP_LINE"
else
  say "WARN the gap could not be measured (the importer's --gap-report did not answer)"
fi

rc_total=0
read_count=0
while IFS= read -r account; do
  [ -n "$account" ] || continue
  read_count=$((read_count + 1))
  args=(--account "$account")
  [ -n "$DAYS" ] && args+=(--days "$DAYS")
  [ -n "$DRY" ] && args+=("$DRY")
  out="$(python3 "$IMPORTER" "${args[@]}" 2>&1)"
  rc=$?
  printf '%s\n' "$out"
  if [ $rc -ne 0 ]; then
    say "FAIL import failed for one account (rc=$rc) — reported, never rendered as an empty inbox"
    rc_total=$rc
  fi
  # What he READ in Gmail since the last run, carried into the house as marks (handle.sh, --by gmail).
  # A failed sync is a WARN, not a failed import: the letters are in; only the read state is stale.
  sync_args=(--account "$account" --sync-read)
  [ -n "$DRY" ] && sync_args+=("$DRY")
  sync_out="$(python3 "$IMPORTER" "${sync_args[@]}" 2>&1)" || say "WARN the read sync failed for one account — the read state may be stale"
  printf '%s\n' "$sync_out"
done <<< "$ACCOUNTS"

mkdir -p "$STATE"
printf '%s gna-mail rc=%s\n' "$(date -Is)" "$rc_total" >> "$STATE/gna-mail.log"
# Freshness the gate can show: a last RUN, not only a last write — an unchanged
# store is a success and must not read as "the desk stopped working". The record also
# carries the WINDOW (mark or backfill) and the GAP the run measured before reading, so the
# notice can say "the desk was blind for N days" without asking the mailbox again.
if [ -d "$HOME_R/state" ]; then
  rec_args=(--record-run --rc "$rc_total" --accounts "$read_count" --gap "${GAP_JSON:-}")
  [ -n "$DAYS" ] && rec_args+=(--days "$DAYS")
  python3 "$IMPORTER" "${rec_args[@]}" >/dev/null 2>&1 || say "WARN the last-run record could not be written"
fi

if [ -x "$RUNES" ]; then
  "$RUNES" gna gna-mail-import --message "mail desk import: rc=$rc_total · accounts=$read_count · window=${DAYS:+days:$DAYS}${DAYS:-mark}" >/dev/null 2>&1 || true

# AS THEY COME (2026-11-05, plan 193): a successful import tells the arm about arrivals it has
# not spoken about before. gna_notify marks each message `notified_at` by appending a version,
# batches the line (the arm has a flood brake), and refuses silently when it cannot speak.
if [ "$rc_total" -eq 0 ] && [ "$MODE" != "import" ]; then :; fi
if [ "$rc_total" -eq 0 ] && [ -x "$ROOT/bin/mail/gna_notify.py" ]; then
  if out="$("$ROOT/bin/mail/gna_notify.py" --nudge 2>&1)"; then
    printf '%s\n' "$out" | sed 's/^/gna-mail[notify] /'
  else
    say "WARN the arm could not be told about new mail: $(printf '%s' "$out" | head -1)"
    "$RUNES" gna gna-mail-notify --message "notify failed: $(printf '%s' "$out" | head -1 | cut -c1-160)" >/dev/null 2>&1 || true
  fi
fi
fi

addresses
health || rc_total=2
exit $rc_total
