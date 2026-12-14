#!/usr/bin/env bash
# nornir-job-daily-briefing.sh - the 07:00 Sága daily seeing.
#
# Sága sees all that happens. This job writes a real, deterministic daily
# briefing — no model call — from four grounded inputs:
#   1. open forge orders parsed from docs/masterplan.md (append-only source)
#   2. live fleet/state under state/ (cron, metas, status, session lock)
#   3. active plan status from memory/plans/*.md
#   4. today's Runes tail from workspace/memory/runes_audit.md
#
# Output: svartalfaheim/<realm>/workspace/memory/daily/YYYY-MM-DD.md
# It is safe to re-run within a day: the file is rebuilt atomically from the
# same inputs, so the operator never accumulates duplicate briefings.
#
# Environment:
#   BROKK_HOME, BROKK_STATE_OVERRIDE, BROKK_REALM
#   BROKK_BRIEF_DIR          explicit output directory override
#   BROKK_BRIEF_MAX_ORDERS   open orders listed (default 15)
#   BROKK_BRIEF_MAX_RUNES    today's runes listed (default 12)
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-daily-briefing.sh - the 07:00 Sága daily seeing.'; exit 0 ;; esac; fi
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

DATE=$(date +%Y-%m-%d)
BRIEF_DIR="${BROKK_BRIEF_DIR:-${YMIR_HOME}/svartalfaheim/$REALM/workspace/memory/daily}"
BRIEF_FILE="$BRIEF_DIR/$DATE.md"
MAX_ORDERS="${BROKK_BRIEF_MAX_ORDERS:-15}"
MAX_RUNES="${BROKK_BRIEF_MAX_RUNES:-12}"
MASTERPLAN="${BROKK_MASTERPLAN:-${YMIR_HOME}/hodd/docs/masterplan.md}"
PLANS_DIR="${BROKK_PLANS_DIR:-${YMIR_HOME}/memory/plans}"

mkdir -p "$BRIEF_DIR" || { printf 'error: cannot create %s\n' "$BRIEF_DIR"; exit 1; }
TMP="$BRIEF_DIR/.$DATE.md.tmp.$$"
: >"$TMP" || { printf 'error: cannot write %s\n' "$BRIEF_DIR"; exit 1; }
trap 'rm -f "$TMP"' EXIT
emit() { printf '%s\n' "$*" >>"$TMP"; }



# ---- 1. Open forge orders -------------------------------------------------
parse_orders() {
  [ -r "$MASTERPLAN" ] || return 0
  awk '
    /^\*\*W[0-9]+ — / {
      match($0, /W[0-9]+/); id=substr($0, RSTART, RLENGTH);
      title=$0; sub(/^\*\*W[0-9]+ — /, "", title); sub(/\*\*[[:space:]]*$/, "", title);
      next
    }
    /^- Status:/ {
      line=$0; sub(/^- Status:[[:space:]]*/, "", line);
      split(line, a, /[.[:space:]]/); status=a[1];
      if (id != "" && status != "") printf "%s|%s|%s\n", id, status, title;
      id="";
    }
  ' "$MASTERPLAN"
}

# ---- 0. The letters nobody sent (draft age) --------------------------------
# A draft is the one piece of correspondence that fails in silence: nobody is waiting for
# it, so nothing reminds anyone. Before the brief is composed, the drafts door is asked
# once, and the answer decides whether the day is clean — `0` clean, `1` a draft has aged
# and must be named, `3` the mailbox could not be read (said out loud, never shown as a
# zero), and a missing grant is the door's own named SKIP. The probe runs first so the
# alarm can sit at the top of the brief it opens.
DRAFTS_DOOR="$ROOT/bin/mail/draft-age.sh"
DRAFTS_LINE=""
DRAFTS_RC=0
if [ -r "$DRAFTS_DOOR" ]; then
  # One call, one answer: the line is what he reads and the exit code is the verdict, so
  # asking twice would read the mailbox twice and could disagree with itself.
  DRAFTS_OUT="$(bash "$DRAFTS_DOOR" --brief 2>/dev/null)"; DRAFTS_RC=$?
  DRAFTS_LINE="$(printf '%s\n' "$DRAFTS_OUT" | head -1)"
  [ -n "$DRAFTS_LINE" ] || DRAFTS_LINE="drafts: the door answered nothing (bin/mail/draft-age.sh)"
else
  DRAFTS_RC=0
  DRAFTS_LINE="drafts: SKIP — the door is missing (bin/mail/draft-age.sh)"
fi

emit "# Daily Briefing — $DATE"
emit ""
if [ "$DRAFTS_RC" = "1" ]; then
  emit "> [!WARNING]"
  emit "> **Unwritten letters have aged.** The day is not clean: ${DRAFTS_LINE#drafts: }"
  emit "> Write each draft or discard it — a draft cannot grow old quietly."
  emit ""
fi
emit "Realm: \`$REALM\` · Home: \`$BROKK_HOME\` · Generated by Sága (Nornir 07:00, deterministic)"
emit ""
emit "## 1. Open Forge Orders"
emit ""
if [ -r "$MASTERPLAN" ]; then
  orders_tmp="$STATE/.brief-orders.$$"
  mkdir -p "$STATE"
  parse_orders >"$orders_tmp"
  total=$(wc -l <"$orders_tmp" | tr -d '[:space:]')
  added=$(grep -c '|ADDED|' "$orders_tmp" 2>/dev/null || true)
  working=$(grep -c '|WORKING|' "$orders_tmp" 2>/dev/null || true)
  blocked=$(grep -c '|BLOCKED|' "$orders_tmp" 2>/dev/null || true)
  emit "Counts: total=${total:-0} added=${added:-0} working=${working:-0} blocked=${blocked:-0}"
  emit ""
  emit "| Order | Status | Title |"
  emit "|---|---|---|"
  grep -E '\|(ADDED|WORKING|BLOCKED)\|' "$orders_tmp" 2>/dev/null | sort | head -n "$MAX_ORDERS" | while IFS='|' read -r oid ostatus otitle; do
    emit "| $oid | $ostatus | $otitle |"
  done
  if [ "${total:-0}" -gt "$MAX_ORDERS" ]; then
    emit ""
    emit "_(truncated — ${total} open orders total; see hodd/docs/masterplan.md §3)_"
  fi
  rm -f "$orders_tmp"
else
  emit "ABSENT: hodd/docs/masterplan.md not readable"
fi
emit ""

# Active queue (§2) — the published next list.
emit "### Active Queue"
emit ""
if [ -r "$MASTERPLAN" ]; then
  awk '/^## 2\. Active Queue/ {on=1; next} /^## 3\./ {on=0} on && /^[0-9]+\. / {print}' "$MASTERPLAN" \
    | while IFS= read -r q; do emit "- ${q#* }"; done
else
  emit "ABSENT: hodd/docs/masterplan.md not readable"
fi
emit ""

# ---- 1b. The ear and the meetings (plan 228 §2 · F1, §5 · F5) ----------------
# Three lines in the order he reads them, each from the door that owns it: the ear's
# own voice (which can say "no call seen in 24h") and the meetings index (which is
# derived from the folders). A door that cannot answer says so; it never prints a 0.
emit "### The ear and the meetings"
emit ""
_snotra_what="$ROOT/bin/records/snotra-what.sh"
if [ -x "$_snotra_what" ] || [ -r "$_snotra_what" ]; then
  ear_line="$(bash "$_snotra_what" now --brief 2>/dev/null | head -1)"
  emit "- ${ear_line:-ear: the door answered nothing}"
else
  emit "- ear: the door is missing (bin/records/snotra-what.sh)"
fi
_meetings="$ROOT/bin/records/meetings.sh"
if [ -r "$_meetings" ]; then
  meet_line="$(bash "$_meetings" brief 2>/dev/null | head -1)"
  emit "- ${meet_line:-meetings: the door answered nothing}"
else
  emit "- meetings: the door is missing (bin/records/meetings.sh)"
fi
emit ""

# ---- 1c. The letters nobody sent ------------------------------------------
# The line the probe above produced, carried in the body where he reads the day's
# correspondence. An aged draft is also the alarm at the top; this is the receipt.
emit "### The letters nobody sent"
emit ""
emit "- $DRAFTS_LINE"
if [ "$DRAFTS_RC" = "3" ]; then
  emit "- the drafts door could not read the mailbox (exit 3) — this is not an empty outbox"
fi
emit ""

# ---- 2. Fleet & state -----------------------------------------------------
emit "## 2. Fleet & State"
emit ""
if [ -x "$SCRIPT_DIR/nornir-cron-start.sh" ]; then
  cron_line=$(BROKK_HOME="$BROKK_HOME" BROKK_STATE_OVERRIDE="$STATE" "$SCRIPT_DIR/nornir-cron-start.sh" --status 2>/dev/null || printf 'cron: status unavailable')
  emit "- ${cron_line:-cron: status unavailable}"
else
  emit "- cron: scheduler not installed"
fi
# Every job judged on the seat that owns it (plan 366). THIS machine reads its own state first and fetches the other
# seats' rows itself; the line names the seat of each trouble row, and nothing waits on the heart.
if [ -x "$SCRIPT_DIR/nornir-status.sh" ]; then
  _ns="$(BROKK_STATE_OVERRIDE="$STATE" timeout 40 bash "$SCRIPT_DIR/nornir-status.sh" 2>/dev/null)"
  _needs="$(printf '%s\n' "$_ns" | sed -n 's/^needs: \([0-9]*\).*/\1/p')"
  if [ "${_needs:-0}" = 0 ]; then emit "- nornir: every scheduled job is where it should be"
  else
    emit "- nornir: ${_needs} job(s) need you"
    printf '%s\n' "$_ns" | awk -F'","' '/^  "(LATE|FAILED|DOWN|DARK)"/{gsub(/^  "/,"",$1); printf "  - %s on %s: %s — next: %s\n", $1, $2, $5, $6}' | sed 's/"$//' | head -6 | while IFS= read -r _l; do emit "$_l"; done
  fi
  unset _ns _needs _l
fi
if [ -r "$STATE/.lock" ]; then
  lock_owner=$(tr -d '[:space:]' <"$STATE/.lock")
  if [ -n "$lock_owner" ] && kill -0 "$lock_owner" 2>/dev/null; then
    emit "- session lock: held by pid $lock_owner (live)"
  else
    emit "- session lock: stale pid ${lock_owner:-empty}"
  fi
else
  emit "- session lock: none (read-only would apply)"
fi
meta_count=$(find "$STATE" -maxdepth 1 -name '*.meta' 2>/dev/null | wc -l | tr -d '[:space:]')
status_count=$(find "$STATE" -maxdepth 1 -name '*.status' 2>/dev/null | wc -l | tr -d '[:space:]')
emit "- task metadata records: ${meta_count:-0}"
emit "- status records: ${status_count:-0}"
if [ "$meta_count" != "0" ]; then
  find "$STATE" -maxdepth 1 -name '*.meta' 2>/dev/null | sort | while IFS= read -r m; do
    emit "  - $(basename "$m"): $(head -n 1 "$m" 2>/dev/null)"
  done
fi
if [ -r "${YMIR_HOME}/svartalfaheim/$REALM/.env.realm" ]; then
  emit "- realm env: present"
else
  emit "- realm env: ABSENT (svartalfaheim/$REALM/.env.realm)"
fi
emit ""

# ---- 3. Active plan status ------------------------------------------------
emit "## 3. Active Plan Status"
emit ""
if [ -d "$PLANS_DIR" ]; then
  for plan in "$PLANS_DIR"/*.md; do
    [ -r "$plan" ] || continue
    pname=$(basename "$plan" .md)
    [ "$pname" = "README" ] && continue
    pstatus=$(grep -m1 -i 'status' "$plan" 2>/dev/null | sed -E 's/^.*[Ss]tatus[*:[:space:]]*//; s/[[:space:]]*$//')
    emit "- \`$pname\` — ${pstatus:-unknown}"
  done
else
  emit "ABSENT: memory/plans/ not readable"
fi
emit ""

# ---- 4. Today's Runes tail ------------------------------------------------
emit "## 4. Today's Runes (${DATE})"
emit ""
runes_file_path runes_path
if [ -r "$runes_path" ]; then
  today_runes=$(grep -F "\"timestamp\":\"$DATE" "$runes_path" 2>/dev/null | tail -n "$MAX_RUNES")
  if [ -n "$today_runes" ]; then
    emit '```jsonl'
    printf '%s\n' "$today_runes" >>"$TMP"
    emit '```'
  else
    emit "No Runes carved today yet."
  fi
else
  emit "ABSENT: $runes_path"
fi
emit ""

# ---- 5. Messages: in · out · owed, and what moved on his list (plan 261) ----
# One door reads every channel (mail where it lies, Telegram from the comms record) and the
# owed shelves; it never sends. Offline here: the brief must not wait on a mailbox.
if [ -r "$SCRIPT_DIR/../records/comms.py" ]; then
  comms_md=$(COMMS_OFFLINE=1 YMIR_HOME="$YMIR_HOME" timeout 60 python3 "$SCRIPT_DIR/../records/comms.py" brief --hours 24 2>/dev/null)
  if [ -n "$comms_md" ]; then
    printf '%s\n' "$comms_md" >>"$TMP"
  else
    emit "## Messages — in · out · owed"
    emit ""
    emit "UNABLE: bin/records/comms.py gave no answer"
  fi
  emit ""
fi

# ---- Next step ------------------------------------------------------------
emit "## Next"
emit ""
emit "Begin from the Active Queue above. Frontend gate stays ahead of backend (plan 29 §0)."

# ---- Open work, readable ---------------------------------------------------
# The SAME record the doors read (TOON in hodd/docs/status), rendered as a list a person
# can read on a phone. Generated here so it cannot drift from the source, and placed at
# the END so the briefing's own header stays first.
if [ -x "$SCRIPT_DIR/../records/open-work.sh" ]; then
  emit ""
  emit "## Open work — what stands unmade"
  emit ""
  "$SCRIPT_DIR/../records/open-work.sh" --md 2>/dev/null \
    | sed -n '/^- /,$p' | head -60 | while IFS= read -r l; do emit "$l"; done
fi

mv "$TMP" "$BRIEF_FILE" || { printf 'error: cannot publish %s\n' "$BRIEF_FILE"; exit 1; }
trap - EXIT
printf 'briefing: wrote %s (%s bytes)\n' "$BRIEF_FILE" "$(wc -c <"$BRIEF_FILE" | tr -d '[:space:]')"

runes_append "nornir" "briefing.written" --realm "$REALM" \
  --message "daily briefing for $DATE written to $BRIEF_FILE" >/dev/null || printf 'briefing: rune append failed (non-fatal)\n'

# AGED DRAFTS ARE HIS DECISION, NOT A BROKEN JOB (2026-11-22): the brief was written, so the job
# succeeded. The old drafts go on his to-do list (one card per day) and in the ledger.
if [ "$DRAFTS_RC" = "1" ]; then
  printf 'briefing: drafts aged — %s (put on the to-do list)\n' "$DRAFTS_LINE"
  runes_append "nornir" "briefing.drafts_aged" --realm "$REALM" \
    --message "$DRAFTS_LINE" >/dev/null 2>&1 || true
  [ -x "$ROOT/bin/records/todo.sh" ] && bash "$ROOT/bin/records/todo.sh" add "Decide the old mail drafts: $DRAFTS_LINE" \
    --lane Today --source daily-briefing --key "drafts-aged:$DATE" >/dev/null 2>&1 || true
fi
exit 0
