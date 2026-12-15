#!/usr/bin/env bash
# claim.sh — the fleet's claims ledger: one task, one holder, visible to every seat (plan 343.12).
#
# Each machine's errand record (state/*.status) is local and ignored by the home's git, so no seat
# could see another's work, and the same PR was reworked twice. A CLAIM is a small file in the
# home's TRACKED shelf state/claims/, shipped through bin/vault/home-sync.sh in the same act that
# writes it, so `git pull` on any seat shows who holds what.
#
#   claim.sh take <key> [--role coder|judge|shipper] [--errand <id>] [--head <sha>] [--adopt-stale]
#   claim.sh show <key> [--role <r>]            # who holds it (exit 1 when nobody does)
#   claim.sh check <key> [--role <r>] [--sync]  # exit 0 free-or-mine, 1 held by another seat
#   claim.sh heartbeat <key> [--role <r>]       # keep a claim fresh (ships at most every 20 min)
#   claim.sh release <key> [--role <r>]         # the holder's seat lets go (file kept, state=released)
#   claim.sh list [--fleet] [--all]             # --fleet pulls the home first and shows every seat
#   claim.sh open <job key> --field k=v…        # a shared job's piece, recorded unheld (bin/fleet/job.sh)
#   claim.sh set <key> --field k=v…             # change a piece's job fields; the holder is untouched
#   claim.sh finish <job key> --field proof=…   # the receiver checked the artifact: state=done, never retaken
#   claim.sh report <key> [--role <r>] [--progress "<words>"] [--pct <0-100>] [--waiting "<words>"] [--pr <url>]
#                   [--done]                    # the holder tells the fleet board how far it is (plan 419 part 8);
#                                               # --done closes a task: or job: key (state=done, with its PR)
#   take also accepts --field task=…, project=…, repo=…, branch=…, agent=… (what the board shows)
#
# Keys (the one grammar):
#   pr:<owner>/<repo>#<n>         plan:<n>.<step>         branch:<owner>/<repo>:<name>
#   job:<job id>.<piece>          one piece of a job shared between machines (plan 386)
#   task:<slug>                   any other task, named in words (plan 419): task:fix-the-calendar-door
#
# Rules:
#   - A claim is per (key, role). A judge and a coder may hold the same PR; two coders may not.
#   - take refuses a key another seat holds FRESH, and names the holder (seat, errand, age).
#   - Stale = no heartbeat for CLAIM_STALE_SECONDS (default 7200, 2 h). A stale claim is OFFERED, never
#     stolen: take refuses it too, unless the caller says --adopt-stale (the old holder is recorded).
#   - A judge claim carries the PR head; a different head is a new judgement and may be taken.
#   - A claim is never deleted (Rule 11): release rewrites it as state=released; git keeps the history.
#   - Layout: <home>/state/claims/<key-name>/<role>
#
# Env: YMIR_SEAT (the seat's name; default: short hostname, and <host>:<thread> inside a Cloudroom thread, so two
#      threads on one machine are two holders) · CLAIM_STALE_SECONDS · CLAIM_NOW (epoch,
#      tests) · CLAIM_NO_SYNC=1 (do not touch git; a stated skip, Rule 25) · CLAIM_SHIP_EVERY (1200)
# Exit: 0 ok · 1 refused (held by another seat) · 2 usage · 3 the home could not be reached/written

# card:
#   id: claim
#   does: take, show and release the one holder of a task across the fleet
#   when: who holds this task; claim a pull request; avoid doing the same work twice
#   run: bin/agents/claim.sh take <key> --role coder --errand <id>
#   effect: write, network
#   test: tests/test_claims_ledger.sh
# end card
set -uo pipefail

# A git hook exports GIT_DIR (and in a worktree, more): left set, every `git -C <home>` below would work on the
# calling repository with the home as its work tree (2026-12-10: a pre-push merged code into the home). Clear them.
unset $(git rev-parse --local-env-vars 2>/dev/null) 2>/dev/null || true

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
STALE="${CLAIM_STALE_SECONDS:-7200}"
SHIP_EVERY="${CLAIM_SHIP_EVERY:-1200}"
# A slow home must not look like a hung claim (P-0107/P-0158, plan 448): every call into the home
# door has a budget, and over it the door says what it waited for instead of hanging.
CLAIM_TIMEOUT="${CLAIM_TIMEOUT:-30}"

usage() { sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; }
case "${1-}" in ""|-h|--help) usage; [ -n "${1-}" ] && exit 0; exit 2 ;; -v|-V|--version) echo "$VERSION"; exit 0 ;; esac

NOW_EPOCH="${CLAIM_NOW:-$(date +%s)}"
now() { printf '%s' "${CLAIM_NOW:-$NOW_EPOCH}"; }
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
# A timestamp already in the ledger's own ISO form is converted in pure bash: a list of N claims
# must not fork `date` twice per item (plan 448, P-0107/P-0158).
epoch() {
  local s="$1"
  if [[ "$s" =~ ^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})Z$ ]]; then
    local y=$((10#${BASH_REMATCH[1]})) m=$((10#${BASH_REMATCH[2]})) d=$((10#${BASH_REMATCH[3]}))
    local hh=$((10#${BASH_REMATCH[4]})) mm=$((10#${BASH_REMATCH[5]})) ss=$((10#${BASH_REMATCH[6]}))
    if [ "$m" -le 2 ]; then y=$((y - 1)); m=$((m + 12)); fi
    local era=$(( (y >= 0 ? y : y - 399) / 400 ))
    local yoe=$(( y - era * 400 ))
    local doy=$(( (153 * (m - 3) + 2) / 5 + d - 1 ))
    local doe=$(( yoe * 365 + yoe / 4 - yoe / 100 + doy ))
    local days=$(( era * 146097 + doe - 719468 ))
    printf '%s' $(( days * 86400 + hh * 3600 + mm * 60 + ss ))
    return
  fi
  date -u -d "$s" +%s 2>/dev/null || echo 0
}
HOST_NAME="$(hostname -s 2>/dev/null || hostname)"
if [ -n "${YMIR_SEAT:-}" ]; then SEAT="$YMIR_SEAT"
elif [ -n "${ROOM_THREAD_ID:-}" ]; then SEAT="$HOST_NAME:$ROOM_THREAD_ID"   # each Cloudroom thread is its own agent
else SEAT="$HOST_NAME"; fi

home_dir() {
  local h
  h="$(bash "$ROOT/bin/vault/hodd.sh" path 2>/dev/null || true)"
  [ -n "$h" ] || return 1
  dirname "$h"
}
HOME_DIR="$(home_dir)" || { echo "claim: no home (YMIR_HOME unresolved)" >&2; exit 3; }
CLAIMS="$HOME_DIR/state/claims"
HS="$ROOT/bin/vault/home-sync.sh"
# a claim only counts when other seats can see it: a write queued for an absent heart is not shared
export YMIR_HOME_DOOR_REQUIRE_LIVE=1

# ── the key grammar ───────────────────────────────────────────────────────────
# normalise <key> → the canonical key on stdout, or return 2. owner/repo are lowercased (GitHub is
# case-insensitive there); a branch NAME and a plan step keep their spelling.
normalise() {
  local k="$1" kind rest o
  kind="${k%%:*}"; rest="${k#*:}"
  case "$kind" in
    pr)
      [[ "$rest" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$ ]] || return 2
      printf 'pr:%s' "$(printf '%s' "$rest" | tr 'A-Z' 'a-z')" ;;
    plan)
      [[ "$rest" =~ ^[0-9]+(\.[0-9A-Za-z_-]+)?$ ]] || return 2
      printf 'plan:%s' "$rest" ;;
    branch)
      [[ "$rest" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+:[^[:space:]:]+$ ]] || return 2
      o="${rest%%:*}"
      printf 'branch:%s:%s' "$(printf '%s' "$o" | tr 'A-Z' 'a-z')" "${rest#*:}" ;;
    job)
      [[ "$rest" =~ ^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$ ]] || return 2
      printf 'job:%s' "$rest" ;;
    task)
      [[ "$rest" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]{0,119}$ ]] || return 2
      printf 'task:%s' "$(printf '%s' "$rest" | tr 'A-Z' 'a-z')" ;;
    *) return 2 ;;
  esac
}
key_dir() {  # <canonical key> → a readable, collision-safe directory name
  local k="$1" safe h
  safe="$(printf '%s' "$k" | sed 's#[^A-Za-z0-9._-]#_#g' | cut -c1-80)"
  h="$(printf '%s' "$k" | cksum | cut -d' ' -f1)"
  printf '%s-%s' "$safe" "$h"
}
valid_role() { case "$1" in coder|judge|shipper) return 0 ;; *) return 1 ;; esac; }

# ── one claim file ────────────────────────────────────────────────────────────
f_get() {
  local f="$1" key="$2" line
  [ -r "$f" ] || return 0
  while IFS= read -r line; do
    case "$line" in
      "$key="*) printf '%s' "${line#*=}"; return 0 ;;
    esac
  done < "$f"
}
claim_file() { printf '%s/%s/%s' "$CLAIMS" "$(key_dir "$1")" "$2"; }

# verdict <file> → free | held | stale | done  (a released, open or missing claim is free)
verdict() {
  local f="$1" st hb ttl
  [ -f "$f" ] || { echo free; return; }
  st="$(f_get "$f" state)"
  [ "$st" != done ] || { echo done; return; }
  [ "$st" = held ] || { echo free; return; }
  hb="$(epoch "$(f_get "$f" heartbeat)")"
  ttl="$(f_get "$f" ttl)"
  case "$ttl" in ''|*[!0-9]*) ttl="$STALE" ;; esac
  if [ $(( $(now) - hb )) -gt "$ttl" ]; then echo stale; else echo held; fi
}
age_h() {  # <iso> → "12m" / "3h05m"
  local s=$(( $(now) - $(epoch "$1") )); [ "$s" -ge 0 ] || s=0
  if [ "$s" -lt 3600 ]; then printf '%sm' $((s/60)); else printf '%sh%02dm' $((s/3600)) $(((s%3600)/60)); fi
}
holder_line() {  # <file>
  printf 'seat %s, errand %s, role %s, started %s, last heartbeat %s ago' \
    "$(f_get "$1" seat)" "$(f_get "$1" errand)" "$(f_get "$1" role)" "$(f_get "$1" started)" "$(age_h "$(f_get "$1" heartbeat)")"
}

# ── the home, through the one door ────────────────────────────────────────────
run_limited() {  # <seconds> <command...> — over the budget it dies, and the caller names the wait
  local secs="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$secs" "$@"; else "$@"; fi
}
sync_in() {  # pull the fleet's claims before reading or taking
  [ "${CLAIM_NO_SYNC:-0}" = 1 ] && return 0
  local rc
  run_limited "$CLAIM_TIMEOUT" env YMIR_HOME="$HOME_DIR" bash "$HS" begin >/dev/null 2>&1; rc=$?
  if [ "$rc" = 124 ]; then
    printf 'claim: timed out after %ss waiting for the home clock refresh (home-sync begin) — reading the local copy\n' "$CLAIM_TIMEOUT" >&2
    return 124
  fi
  return "$rc"
}
rel() { printf 'state/claims/%s/%s' "$(key_dir "$1")" "$2"; }
ship_claim() {  # <canonical key> <role> <message> → 0 shared · 3 the race was lost · 4 not shared
  local k="$1" role="$2" msg="$3" rc
  [ "${CLAIM_NO_SYNC:-0}" = 1 ] && return 0
  run_limited "$CLAIM_TIMEOUT" env YMIR_HOME="$HOME_DIR" bash "$HS" ship "$msg" "$(rel "$k" "$role")" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 124 ]; then
    printf 'claim: timed out after %ss waiting for the home push (home-sync ship %s) — kept locally, not shared yet\n' "$CLAIM_TIMEOUT" "$(rel "$k" "$role")" >&2
    return 4
  fi
  [ "$rc" = 0 ] && return 0
  [ "$rc" = 3 ] && return 3
  return 4
}
undo_local() {  # <canonical key> <role> <message> — drop OUR unpushed commit and file after a lost race
  local k="$1" role="$2" msg="$3" r; r="$(rel "$k" "$role")"
  if [ "$(git -C "$HOME_DIR" log -1 --format=%s 2>/dev/null)" = "$msg" ]; then
    git -C "$HOME_DIR" reset -q --mixed HEAD~1 2>/dev/null || true
  fi
  git -C "$HOME_DIR" checkout -q -- "$r" 2>/dev/null || rm -f "$HOME_DIR/$r"
  sync_in
}

# the fields a job's piece carries through every rewrite of its claim
JOB_FIELDS="owner item artifact after assigned pace opened reported refused stall_told proof verified_by finished"
# the fields the fleet board shows (plan 419 part 8), kept through every rewrite like a job's
BOARD_FIELDS="machine thread agent task project repo branch progress pct waiting pr updated shipped"
JOB_FIELDS="$JOB_FIELDS $BOARD_FIELDS"
set_field() {  # <file> <name> <value> — replace or append one line
  local f="$1" k="$2" v="$3" tmp
  tmp="$(mktemp)"; { grep -v "^$k=" "$f" 2>/dev/null; printf '%s=%s\n' "$k" "$v"; } >"$tmp"; cat "$tmp" >"$f"; rm -f "$tmp"
}
apply_fields() {  # <file> — the --field pairs, refused when the name is not a job field
  local pair k
  for pair in ${FIELDS[@]+"${FIELDS[@]}"}; do
    k="${pair%%=*}"
    case " $JOB_FIELDS " in *" $k "*) set_field "$1" "$k" "$(printf '%s' "${pair#*=}" | tr '\n\r' '  ')" ;;
      *) echo "claim: '$k' is not a job field ($JOB_FIELDS)" >&2; return 2 ;; esac
  done
}

write_claim() {  # <file> <key> <role> <errand> <head> <extra-note>
  local f="$1" t kept=""; t="$(now)"
  mkdir -p "$(dirname "$f")"
  [ -f "$f" ] && kept="$(grep -E "^($(printf '%s' "$JOB_FIELDS" | tr ' ' '|'))=" "$f" 2>/dev/null)"
  {
    printf 'key=%s\n' "$2"
    printf 'role=%s\n' "$3"
    printf 'state=held\n'
    printf 'seat=%s\n' "$SEAT"
    printf 'owner=%s:%s\n' "$SEAT" "$4"
    printf 'errand=%s\n' "$4"
    printf 'head=%s\n' "$5"
    printf 'started=%s\n' "$(iso "$t")"
    printf 'heartbeat=%s\n' "$(iso "$t")"
    printf 'ttl=%s\n' "$STALE"
    printf 'expires=%s\n' "$(iso "$((t + STALE))")"
    [ -n "${6:-}" ] && printf 'note=%s\n' "$6"
    [ -n "$kept" ] && printf '%s\n' "$kept"
  } >"$f"
}

# ── commands ──────────────────────────────────────────────────────────────────
cmd="$1"; shift
KEY=""; ROLE="coder"; ERRAND=""; HEAD=""; ADOPT=0; FLEET=0; ALL=0; SYNC=0; FIELDS=(); DONE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --role) ROLE="${2-}"; shift 2 ;;
    --errand) ERRAND="${2-}"; shift 2 ;;
    --head) HEAD="${2-}"; shift 2 ;;
    --field) FIELDS+=("${2-}"); shift 2 ;;
    --progress) FIELDS+=("progress=${2-}"); shift 2 ;;
    --pct) FIELDS+=("pct=${2-}"); shift 2 ;;
    --waiting) FIELDS+=("waiting=${2-}"); shift 2 ;;
    --pr) FIELDS+=("pr=${2-}"); shift 2 ;;
    --done) DONE=1; shift ;;
    --adopt-stale) ADOPT=1; shift ;;
    --fleet) FLEET=1; shift ;;
    --all) ALL=1; shift ;;
    --sync) SYNC=1; shift ;;
    -*) echo "claim: unknown flag $1" >&2; exit 2 ;;
    *) [ -z "$KEY" ] && KEY="$1" || { echo "claim: one key only" >&2; exit 2; }; shift ;;
  esac
done
valid_role "$ROLE" || { echo "claim: role must be coder|judge|shipper (got $ROLE)" >&2; exit 2; }

need_key() {
  [ -n "$KEY" ] || { echo "claim: $cmd needs a key (pr:<o>/<r>#<n> | plan:<n>.<step> | branch:<o>/<r>:<name> | job:<id>.<piece> | task:<slug>)" >&2; exit 2; }
  KEY="$(normalise "$KEY")" || { echo "claim: bad key — use pr:<owner>/<repo>#<n>, plan:<n>.<step>, branch:<owner>/<repo>:<name>, job:<id>.<piece> or task:<slug>" >&2; exit 2; }
}

case "$cmd" in
  take)
    need_key; [ -n "$ERRAND" ] || ERRAND="${YMIR_ERRAND:-${ROOM_THREAD_ID:-$ROLE-$$}}"
    sync_in || echo "claim: the home could not be pulled — taking on the local view (UNVERIFIED)" >&2
    f="$(claim_file "$KEY" "$ROLE")"; v="$(verdict "$f")"; note=""
    if [ "$v" = done ]; then
      printf 'claim: %s is done (checked by %s) — a finished piece is not taken again\n' "$KEY" "$(f_get "$f" verified_by)" >&2; exit 1
    fi
    if [ "$v" != free ]; then
      hseat="$(f_get "$f" seat)"; herr="$(f_get "$f" errand)"
      if [ "$hseat" = "$SEAT" ] && { [ "$herr" = "$ERRAND" ] || [ "$v" = stale ]; }; then
        :  # this seat's own claim, same errand (or its own stale one): refresh it
      elif [ "$ROLE" = judge ] && [ -n "$HEAD" ] && [ -n "$(f_get "$f" head)" ] && [ "$(f_get "$f" head)" != "$HEAD" ]; then
        note="a new head ($HEAD): the earlier judgement was for $(f_get "$f" head)"
      elif [ "$v" = stale ] && [ "$ADOPT" = 1 ]; then
        note="adopted from $hseat/$herr after $(age_h "$(f_get "$f" heartbeat)") without a heartbeat"
      else
        if [ "$v" = stale ]; then
          printf 'claim: %s (%s) is STALE and offered, not taken — %s\n' "$KEY" "$ROLE" "$(holder_line "$f")" >&2
          printf 'help: if that errand is dead, take it deliberately: claim.sh take %s --role %s --errand %s --adopt-stale\n' "$KEY" "$ROLE" "$ERRAND" >&2
        else
          printf 'claim: %s is held — %s\n' "$KEY" "$(holder_line "$f")" >&2
          printf 'help: pick another task, or wait for seat %s (claim.sh show %s --role %s)\n' "$hseat" "$KEY" "$ROLE" >&2
        fi
        exit 1
      fi
    fi
    prev_seat="$(f_get "$f" seat)"
    write_claim "$f" "$KEY" "$ROLE" "$ERRAND" "$HEAD" "$note"
    # what the fleet board shows beside the claim (plan 419 part 8): where it runs, and what the caller named
    set_field "$f" machine "$HOST_NAME"; set_field "$f" updated "$(iso "$(now)")"
    [ -n "${ROOM_THREAD_ID:-}" ] && set_field "$f" thread "$ROOM_THREAD_ID"
    [ "$prev_seat" = "$SEAT" ] || for _bf in progress pct waiting pr; do sed -i "/^$_bf=/d" "$f"; done   # a new holder starts a fresh report
    apply_fields "$f" || exit 2
    msg="claims: $SEAT takes $KEY as $ROLE ($ERRAND)"
    ship_claim "$KEY" "$ROLE" "$msg"; rc=$?
    if [ "$rc" = 3 ]; then
      undo_local "$KEY" "$ROLE" "$msg"
      f2="$(claim_file "$KEY" "$ROLE")"
      printf 'claim: lost the race for %s — %s\n' "$KEY" "$( [ -f "$f2" ] && holder_line "$f2" || echo 'another seat took it first')" >&2
      exit 1
    fi
    [ "$rc" = 4 ] && echo "claim: $KEY is claimed here but NOT shared — the home could not be pushed; other seats cannot see it yet" >&2
    printf 'claim[1]{key,role,seat,errand,state}:\n  "%s","%s","%s","%s","%s"\n' "$KEY" "$ROLE" "$SEAT" "$ERRAND" "$([ "$rc" = 0 ] && echo shared || echo local-only)"
    ;;

  open|set|finish)
    need_key
    case "$KEY" in job:*) ;; *) echo "claim: $cmd is for a job's piece (job:<id>.<piece>)" >&2; exit 2 ;; esac
    sync_in || echo "claim: the home could not be pulled — writing on the local view (UNVERIFIED)" >&2
    f="$(claim_file "$KEY" "$ROLE")"
    if [ "$cmd" = open ]; then
      [ ! -f "$f" ] || { echo "claim: $KEY already exists — a piece is opened once" >&2; exit 1; }
      mkdir -p "$(dirname "$f")"
      printf 'key=%s\nrole=%s\nstate=open\nopened=%s\n' "$KEY" "$ROLE" "$(iso "$(now)")" >"$f"
    else
      [ -f "$f" ] || { echo "claim: $KEY was never opened" >&2; exit 1; }
      [ "$(verdict "$f")" != done ] || { echo "claim: $KEY is done — its record is closed" >&2; exit 1; }
    fi
    apply_fields "$f" || exit 2
    if [ "$cmd" = finish ]; then
      set_field "$f" state done; set_field "$f" finished "$(iso "$(now)")"; set_field "$f" verified_by "$SEAT"
    fi
    ship_claim "$KEY" "$ROLE" "claims: $SEAT ${cmd}s $KEY"; rc=$?
    [ "$rc" = 0 ] || echo "claim: $KEY is written here but NOT shared (home-sync exit $rc)" >&2
    printf 'claim[1]{key,role,state,shared}:\n  "%s","%s","%s","%s"\n' "$KEY" "$ROLE" "$(f_get "$f" state)" "$([ "$rc" = 0 ] && echo yes || echo no)"
    ;;

  report)
    need_key; f="$(claim_file "$KEY" "$ROLE")"
    [ -f "$f" ] && [ "$(f_get "$f" state)" = held ] && [ "$(f_get "$f" seat)" = "$SEAT" ] \
      || { echo "claim: $KEY ($ROLE) is not held by this seat ($SEAT) — take it first (claim.sh take $KEY)" >&2; exit 1; }
    for pair in ${FIELDS[@]+"${FIELDS[@]}"}; do
      case "$pair" in pct=*) v="${pair#pct=}"; [[ "$v" =~ ^[0-9]{1,3}$ ]] && [ "$v" -le 100 ] \
        || { echo "claim: --pct is a whole number from 0 to 100 (got $v)" >&2; exit 2; } ;; esac
    done
    # Only a task: or job: key is CLOSED. A pr:, branch: or plan: claim is judged and reworked again, so marking it
    # done would lock the same key against the next round (2026-12-13: a judged PR could never be reworked again).
    if [ "$DONE" = 1 ]; then
      case "$KEY" in
        task:*|job:*) ;;
        *) echo "claim: --done closes a task: or job: key only — $KEY is judged again, so report it with --progress and leave it open" >&2; exit 2 ;;
      esac
    fi
    [ "${#FIELDS[@]}" -gt 0 ] || [ "$DONE" = 1 ] || { echo "claim: report needs --progress, --pct, --waiting, --pr or --done" >&2; exit 2; }
    apply_fields "$f" || exit 2
    t="$(now)"; set_field "$f" updated "$(iso "$t")"; set_field "$f" heartbeat "$(iso "$t")"
    if [ "$DONE" = 1 ]; then
      set_field "$f" state done; set_field "$f" finished "$(iso "$t")"; set_field "$f" verified_by "$SEAT"
      set_field "$f" waiting ""; [ -n "$(f_get "$f" pct)" ] && set_field "$f" pct 100
    fi
    # A report is a meaningful event, but a report every minute would flood the home: ship when the task is done,
    # when a PR is named, or when the shared copy is older than CLAIM_REPORT_SHIP_EVERY (default 300 s).
    last="$(epoch "$(f_get "$f" shipped)")"; force=0
    [ "$DONE" = 1 ] && force=1
    case " ${FIELDS[*]:-} " in *" pr="*) force=1 ;; esac
    shared=kept-local
    if [ "$force" = 1 ] || [ $(( t - last )) -ge "${CLAIM_REPORT_SHIP_EVERY:-300}" ]; then
      set_field "$f" shipped "$(iso "$t")"
      if ship_claim "$KEY" "$ROLE" "claims: $SEAT reports on $KEY"; then shared=shared
      else echo "claim: the report is kept here, NOT shared — the home could not be pushed" >&2; fi
    fi
    printf 'claim[1]{key,role,state,progress,pct,pr,shared}:\n  "%s","%s","%s","%s","%s","%s","%s"\n' "$KEY" "$ROLE" \
      "$(f_get "$f" state)" "$(f_get "$f" progress)" "$(f_get "$f" pct)" "$(f_get "$f" pr)" "$shared"
    ;;

  show)
    need_key; sync_in || true
    f="$(claim_file "$KEY" "$ROLE")"; v="$(verdict "$f")"
    if [ "$v" = free ]; then printf 'claim[1]{key,role,state}:\n  "%s","%s","free"\n' "$KEY" "$ROLE"; exit 1; fi
    printf 'claim[1]{key,role,state,seat,errand,started,heartbeat_age}:\n  "%s","%s","%s","%s","%s","%s","%s"\n' \
      "$KEY" "$ROLE" "$v" "$(f_get "$f" seat)" "$(f_get "$f" errand)" "$(f_get "$f" started)" "$(age_h "$(f_get "$f" heartbeat)")"
    ;;

  check)
    need_key
    if [ "$SYNC" = 1 ]; then
      sync_in; src=$?
      if [ "$src" = 124 ]; then
        printf 'claim: timed out after %ss waiting for the claims ledger refresh (home-sync begin) — cannot judge %s\n' "$CLAIM_TIMEOUT" "$KEY" >&2
        exit 2
      fi
      [ "$src" = 0 ] || echo "claim: the home could not be pulled — checking the local view" >&2
    fi
    f="$(claim_file "$KEY" "$ROLE")"; v="$(verdict "$f")"
    if [ "$v" = held ] && [ "$(f_get "$f" seat)" != "$SEAT" ]; then
      printf 'claim: %s is held by another seat — %s\n' "$KEY" "$(holder_line "$f")" >&2; exit 1
    fi
    printf 'claim[1]{key,role,verdict}:\n  "%s","%s","%s"\n' "$KEY" "$ROLE" "$([ "$v" = held ] && echo mine || echo "$v")"
    ;;

  heartbeat)
    need_key; f="$(claim_file "$KEY" "$ROLE")"
    [ -f "$f" ] && [ "$(f_get "$f" state)" = held ] && [ "$(f_get "$f" seat)" = "$SEAT" ] \
      || { echo "claim: $KEY ($ROLE) is not held by this seat ($SEAT) — nothing to refresh" >&2; exit 1; }
    prev="$(epoch "$(f_get "$f" heartbeat)")"
    sed -i "s/^heartbeat=.*/heartbeat=$(iso "$(now)")/" "$f"
    # Rewriting is free; committing every beat would flood the home. Ship only when the shared
    # copy has aged past CLAIM_SHIP_EVERY — far inside the 2 h stale line.
    if [ $(( $(now) - prev )) -ge "$SHIP_EVERY" ]; then
      ship_claim "$KEY" "$ROLE" "claims: $SEAT keeps $KEY as $ROLE" || echo "claim: heartbeat kept locally, not shared" >&2
    fi
    printf 'claim[1]{key,role,heartbeat}:\n  "%s","%s","%s"\n' "$KEY" "$ROLE" "$(f_get "$f" heartbeat)"
    ;;

  release)
    need_key; sync_in || true
    f="$(claim_file "$KEY" "$ROLE")"
    [ -f "$f" ] || { printf 'claim[1]{key,role,state}:\n  "%s","%s","free"\n' "$KEY" "$ROLE"; exit 0; }
    [ "$(verdict "$f")" != done ] || { printf 'claim[1]{key,role,state}:\n  "%s","%s","done"\n' "$KEY" "$ROLE"; exit 0; }
    if [ "$(f_get "$f" state)" = held ] && [ "$(f_get "$f" seat)" != "$SEAT" ]; then
      printf 'claim: %s is held by another seat — only its holder releases it: %s\n' "$KEY" "$(holder_line "$f")" >&2; exit 1
    fi
    sed -i 's/^state=.*/state=released/' "$f"; printf 'released=%s\n' "$(iso "$(now)")" >>"$f"
    ship_claim "$KEY" "$ROLE" "claims: $SEAT releases $KEY as $ROLE" || echo "claim: release kept locally, not shared" >&2
    printf 'claim[1]{key,role,state}:\n  "%s","%s","released"\n' "$KEY" "$ROLE"
    ;;

  list)
    # A FLEET LISTING IS CACHED FOR A MINUTE (measured 2026-12-09). The hall redraws its Work panel every minute and
    # each redraw shells out here with --fleet, which pulls the home and prints every seat's claims: on a fleet with a
    # dozen open pull requests that became 1536 processes in one sample and a 1674-forks-a-second storm on an 11 GB
    # box. A listing sixty seconds old is a listing; a storm is not. Only the READ is cached — take, release and
    # heartbeat never are — and YMIR_CLAIMS_CACHE_SECONDS=0 turns it off for a caller that must see the instant.
    # The cache is keyed by the home it read (a test's fake home never meets the live fleet's listing), lives in the
    # user's own runtime directory, and is skipped while CLAIM_NOW fakes the clock (its ages would be wrong).
    if [ "$FLEET" = 1 ] && [ "$ALL" = 0 ] && [ -z "${_CLAIMS_CACHE_BYPASS:-}" ] && [ -z "${CLAIM_NOW:-}" ]; then
      _ttl="${YMIR_CLAIMS_CACHE_SECONDS:-60}"
      if [ "$_ttl" -gt 0 ] 2>/dev/null; then
        _cdir="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
        _cache="$_cdir/ymir-claims-fleet.$(id -u).$(printf '%s' "$HOME_DIR" | cksum | cut -d' ' -f1)"
        if [ -f "$_cache" ] && [ ! -L "$_cache" ] && [ -O "$_cache" ]; then
          _age=$(( $(date +%s) - $(stat -c %Y "$_cache" 2>/dev/null || stat -f %m "$_cache" 2>/dev/null || echo 0) ))
          [ "$_age" -ge 0 ] && [ "$_age" -lt "$_ttl" ] && { cat "$_cache"; exit 0; }
        fi
        # "$@" is consumed by the argument loop, so the read is rebuilt rather than forwarded
        if _CLAIMS_CACHE_BYPASS=1 bash "${BASH_SOURCE[0]}" list --fleet >"$_cache.tmp.$$" 2>/dev/null; then
          mv -f "$_cache.tmp.$$" "$_cache"
          cat "$_cache"
          exit 0
        fi
        rm -f "$_cache.tmp.$$"
      fi
    fi
    [ "$FLEET" = 1 ] && { sync_in || echo "claim: the home could not be pulled — this is the LOCAL view" >&2; }
    # ONE PASS OVER THE CLAIMS (plan 448, P-0107/P-0158): the per-claim shell substitutions
    # forked a subshell per field. Python reads the same claim files and prints the same rows.
    python3 - "$CLAIMS" "$SEAT" "$ALL" "$FLEET" "$STALE" "$(now)" <<'PYCLAIMS'
import os, sys
from datetime import datetime, timezone
from pathlib import Path

claims, seat, all_flag, fleet, stale, now = sys.argv[1:7]
all_flag, fleet, stale, now = int(all_flag), int(fleet), int(stale), int(now)


def fields(path):
    out = {}
    try:
        for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                if k not in out:
                    out[k] = v
    except OSError:
        pass
    return out


def epoch(s):
    try:
        return int(datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc).timestamp())
    except (ValueError, TypeError):
        return 0


def verdict(f):
    st = fields(f).get("state", "")
    if st == "done":
        return "done"
    if st != "held":
        return "free"
    hb = epoch(fields(f).get("heartbeat", ""))
    return "stale" if now - hb > stale else "held"


def age_h(hb):
    s = now - epoch(hb)
    if s < 0:
        s = 0
    if s < 3600:
        return f"{s // 60}m"
    return f"{s // 3600}h{(s % 3600) // 60:02d}m"


print("claims[]{key,role,seat,errand,state,heartbeat_age}:")
n = 0
root = Path(claims)
files = sorted(p for p in root.glob("*/*") if p.is_file()) if root.is_dir() else []
for f in files:
    v = verdict(f)
    if v in ("free", "done") and all_flag == 0:
        continue
    d = fields(f)
    if fleet == 0 and d.get("seat", "") != seat:
        continue
    if v == "free":
        v = "released"
    print(f'  "{d.get("key", "")}","{d.get("role", "")}","{d.get("seat", "")}",'
          f'"{d.get("errand", "")}","{v}","{age_h(d.get("heartbeat", ""))}"')
    n += 1
if n == 0:
    print("  # nothing is claimed" + (" by any seat" if fleet == 1 else f" by seat {seat}"))
PYCLAIMS
    ;;

  *) echo "claim: unknown command $cmd" >&2; usage >&2; exit 2 ;;
esac
