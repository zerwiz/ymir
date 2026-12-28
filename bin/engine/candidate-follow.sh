#!/usr/bin/env bash
# candidate-follow.sh — a RULES/59 candidate reaches every machine by itself (plan 434, step 7).
#
#   candidate-follow.sh enrol-fleet <branch> [--plan N] [--head <sha>] [--app <id>]   cutting the candidate: mark every other machine
#   candidate-follow.sh tick                 each machine's own 5-minute loop (Nornir): a new marker → build, flip, check, report
#   candidate-follow.sh row-in <branch> <row-base64>   a machine's candidate-table JSON row arrives (over its road)
#   candidate-follow.sh watch                a machine that has not answered within an hour pages (plan 430)
#   candidate-follow.sh fold [--dry-run]     finished branches waiting over 2 hours are folded into the next candidate
#   candidate-follow.sh summary              one line: how many rows are in (Saga's head)
#
# THE ROAD. The cutter marks each machine over that machine's own road (the fleet registry's user and tailnet name,
# the one bin/fleet/arm-send.sh uses): it runs runtime-candidate.sh enrol there, with --from <the cutter>. A machine
# that cannot be reached, or whose pin is too old to know the verb, is written down as `not-enrolled`, its arm holder
# is handed the one by-hand line, and the hour clock runs for it like for any silent machine.
#
# THE LOOP. tick is a no-op until a marker names a head this machine has not applied. Then it builds and flips
# (runtime-deploy.sh: the release is proved app by app before the link moves), runs the checks (Eir), writes its row
# and sends the row to the machine that cut the candidate. One head is tried at most three times: a failing head is
# reported once as FAIL and left alone until the head moves or the machine is enrolled again. A call on the desk
# (bin/desk/in-call.sh holder) defers the move: units are not restarted under a call.
#
# THE LEDGER. The cutter keeps state/runtime-candidate.fleet, append-only: at<TAB>branch<TAB>machine<TAB>status<TAB>head<TAB>detail,
# and each machine's newest row as candidate-table.py JSON at state/runtime-candidate.rows/<branch>/<machine>.json.
# The newest line per machine and branch is its standing. watch pages `silent` for a machine still at enrolled or
# not-enrolled an hour after it, once, with the command that mends it; a page that fails to send is tried again.
#
# THE FOLD. A finished errand (gather.sh --list-finished) whose branch is not in the current candidate within 2 hours
# is gathered, with every other finished branch, into a new candidate (gather.sh --finished --candidate), which enrols the
# fleet again. The same set that failed is not retried for 6 hours.
#
# Env (test seams in brackets): YMIR_RUNTIME_DIR · YMIR_CANDIDATE_SILENT_MIN (60) · YMIR_CANDIDATE_FOLD_MIN (120) ·
#   YMIR_CANDIDATE_REMOTE [<cmd> <machine> <script under the pin> <args…>] · YMIR_CANDIDATE_DEPLOY · YMIR_CANDIDATE_CHECK ·
#   YMIR_CANDIDATE_NOTIFY · YMIR_CANDIDATE_ARM_SEND · YMIR_CANDIDATE_GATHER · YMIR_CANDIDATE_INCALL · YMIR_FLEET_REGISTRY
# Exit: 0 done or nothing to do · 1 a fault or a FAIL row · 2 usage.

# card:
#   id: candidate-follow
#   does: put a RULES/59 candidate on every machine by itself, collect each machine's row, page a silent one, fold finished branches in
#   when: candidate round; enrol the fleet; a machine did not answer the candidate; fold finished branches into the next round
#   run: bin/engine/candidate-follow.sh tick
#   effect: write, network
#   test: bin/engine/tests/test_candidate_follow.sh
#   reason: enrolment by hand left the heart out and made new branches wait for someone to cut round 2 (plan 434)
# end card
set -uo pipefail
HERE="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$HERE/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
. "$HERE/candidate-lib.sh"
home=""
declare -f ymir_home_root >/dev/null 2>&1 && ymir_home_root home 2>/dev/null
[ -n "$home" ] || home="${YMIR_HOME:-}"
conf="${home:+$home/config/runtime.env}"
[ -n "$conf" ] && [ -r "$conf" ] && . "$conf"
PIN="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
STATE=""; candidate_state_dir STATE
[ -n "$STATE" ] || { printf 'error: no home, so no state to keep the ledger in\n' >&2; exit 1; }
LEDGER="$STATE/runtime-candidate.fleet"
FOLDLAST="$STATE/runtime-candidate.fold"
ROWS="$STATE/runtime-candidate.rows"
ROW_LOCAL="$STATE/runtime-candidate.row"
MARKER_DOOR="$HERE/runtime-candidate.sh"
REG="${YMIR_FLEET_REGISTRY:-$home/hodd/data/fleet.json}"
ME="${YMIR_CANDIDATE_ME:-$(hostname -s 2>/dev/null | tr "A-Z" "a-z")}"
SILENT_MIN="${YMIR_CANDIDATE_SILENT_MIN:-60}"
FOLD_MIN="${YMIR_CANDIDATE_FOLD_MIN:-120}"
now() { date -u +%FT%TZ; }
epoch_of() { date -u -d "$1" +%s 2>/dev/null || date -j -u -f %FT%TZ "$1" +%s 2>/dev/null; }
die() { printf 'error: %s\n' "$1" >&2; exit "${2:-1}"; }
field() { local v=""; candidate_field v "$1"; printf '%s' "$v"; }
oneline() { tr '\n\t' '  ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-"${1:-240}"; }
marker_branch() { local b=""; candidate_field b branch; [ -n "$(field gone)" ] || printf '%s' "$b"; }
safe_name() { printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'; }
safe_branch() { printf '%s' "$1" | tr '/ ' '__'; }
apps_root() { printf '%s' "${YMIR_APPS_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/ymir-apps}"; }
app_installed() { local d; d="$(apps_root)/$1"; [ -L "$d/current" ] || [ -d "$d/repo/.git" ]; }
app_release() { local d; d="$(apps_root)/$1"; [ -L "$d/current" ] && basename "$(readlink "$d/current")" || true; }

ledger() {  # <branch> <machine> <status> <head> <detail…>
  local b="$1" m="$2" s="$3" h="$4"; shift 4
  mkdir -p "$STATE" && printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(now)" "$b" "$m" "$s" "${h:0:12}" "$(printf '%s' "$*" | oneline)" >>"$LEDGER"
}
standing() {  # <branch> — the newest line per machine: at machine status head detail
  [ -r "$LEDGER" ] || return 0
  awk -F'\t' -v b="$1" '$2 == b { last[$3] = $1 "\t" $3 "\t" $4 "\t" $5 "\t" $6 } END { for (m in last) print last[m] }' "$LEDGER" | sort -k2,2
}

# a machine's road: user@tailnet from the fleet registry (what arm-send.sh uses), or nothing
road() {
  python3 - "$REG" "$1" <<'PY' 2>/dev/null
import json, sys
h = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
if h.get("user") and h.get("tailnet"): print(f"{h['user']}@{h['tailnet']}")
PY
}
fleet_hosts() {  # every other machine; without a test seam only those with a road
  python3 - "$REG" "$ME" "${YMIR_CANDIDATE_REMOTE:+all}" <<'PY' 2>/dev/null
import json, sys
reg, me, everyone = sys.argv[1], sys.argv[2], sys.argv[3]
for k, v in (json.load(open(reg)).get("hosts") or {}).items():
    if k.lower() == me: continue
    if everyone or (v.get("user") and v.get("tailnet")): print(k)
PY
}
remote() {  # <machine> <script under the pin> [args…] — run a verb of the pin on that machine
  local host="$1" rel="$2"; shift 2
  if [ -n "${YMIR_CANDIDATE_REMOTE:-}" ]; then "$YMIR_CANDIDATE_REMOTE" "$host" "$rel" "$@"; return; fi
  local r q="" a; r="$(road "$host")"
  [ -n "$r" ] || { printf 'no road to %s in %s\n' "$host" "$REG" >&2; return 2; }
  for a in "$@"; do q="$q $(printf '%q' "$a")"; done
  timeout 120 ssh -o BatchMode=yes -o ConnectTimeout=8 "$r" \
    "bash -lc 'd=\${YMIR_RUNTIME_DIR:-\$HOME/ymir-runtime}; cd \$d && bash $rel$(printf '%s' "$q" | sed "s/'/'\\\\''/g")'"
}
tell_arm() {  # <machine> <line> — hand that machine's arm holder one line
  local send="${YMIR_CANDIDATE_ARM_SEND:-$ROOT/bin/fleet/arm-send.sh}"
  [ -f "$send" ] || return 1
  timeout 200 bash "$send" "$1" "$2" >/dev/null 2>&1
}
page() {  # <key> <message> — plan 430's page tier; returns the sender's status so a caller knows whether it landed
  local send="${YMIR_CANDIDATE_NOTIFY:-$ROOT/bin/notify/send.sh}" tier=() rc=0
  printf 'PAGE\t%s\n' "$2"
  if [ -f "$send" ]; then
    grep -q -- '--tier)' "$send" && tier=(--tier page)
    bash "$send" --source runtime-candidate --severity HIGH --key "$1" --message "$2" ${tier[@]+"${tier[@]}"} >/dev/null 2>&1 || rc=$?
  fi
  return "$rc"
}
byhand() { printf 'bash ~/ymir-runtime/bin/engine/runtime-candidate.sh enrol %s%s%s --from %s' "$1" "${3:+ --app $3}" "${2:+ --plan $2}" "$ME"; }

# ── enrol-fleet ──────────────────────────────────────────────────────────────
enrol_fleet() {
  local branch="${1:-}" plan="" head="" app="" h out rc by n_ok=0 n_no=0
  [ -n "$branch" ] || die "enrol-fleet needs a branch" 2
  shift
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$1 needs a value" 2
    case "$1" in --plan) plan="$2" ;; --head) head="$2" ;; --app) app="$2" ;; *) die "unknown flag $1" 2 ;; esac
    shift 2
  done
  by="$(sed -n 's/^primary=//p' "$HOME/.pi/agent/extensions/.ymir-seat" 2>/dev/null | head -1)"
  for h in $(fleet_hosts); do
    out="$(remote "$h" bin/engine/runtime-candidate.sh enrol "$branch" ${plan:+--plan "$plan"} ${head:+--head "$head"} ${app:+--app "$app"} --from "$ME" --by "${by:-$ME}" 2>&1)"; rc=$?
    if [ "$rc" = 0 ]; then
      ledger "$branch" "$h" enrolled "$head" "marked over its road${app:+ for app $app}"
      printf 'enrolled\t%s\n' "$h"; n_ok=$((n_ok + 1))
    else
      ledger "$branch" "$h" not-enrolled "$head" "$(printf '%s' "$out" | tail -1)"
      printf 'not-enrolled\t%s\t%s\n' "$h" "$(printf '%s' "$out" | tail -1 | oneline 120)"
      tell_arm "$h" "candidate $branch: your machine could not be marked over its road — mark it: $(byhand "$branch" "$plan" "$app") && bash ~/ymir-runtime/bin/engine/candidate-follow.sh tick" \
        && printf 'told\t%s\tthe by-hand line\n' "$h"
      n_no=$((n_no + 1))
    fi
  done
  printf 'fleet\t%s marked, %s not marked, this machine already; each answers within %s minutes or pages\n' "$n_ok" "$n_no" "$SILENT_MIN"
}

# ── tick ─────────────────────────────────────────────────────────────────────
lockdir="$STATE/.candidate-follow.lock"
take_lock() {  # a lock older than 90 minutes is a dead build's
  if ! mkdir "$lockdir" 2>/dev/null; then
    find "$lockdir" -maxdepth 0 -mmin +90 -exec rmdir {} \; 2>/dev/null
    mkdir "$lockdir" 2>/dev/null || return 1
  fi
  trap 'rmdir "$lockdir" 2>/dev/null' EXIT
}
in_call() {
  local c="${YMIR_CANDIDATE_INCALL:-$ROOT/bin/desk/in-call.sh}"
  [ -f "$c" ] && [ -n "$(timeout 10 bash "$c" holder 2>/dev/null)" ]
}
make_row() {  # <head> <app> <verdict> <detail> <release> <units> <eir> <contracts> <tests> <apps_check> <apps_json>
  python3 - "$ME" "$@" <<'PY'
import json, sys
me, head, app, verdict, detail, release, units, eir, contracts, tests, apps_check, apps_json = sys.argv[1:13]
try:
    apps = json.loads(apps_json or "{}")
except Exception:
    apps = {}
row = {"machine": me, "head": head, "release": release or "n/a",
       "units": units or "n/a", "eir": eir or "n/a", "contracts": contracts or "n/a",
       "tests": tests or "n/a", "apps_check": apps_check or "n/a", "apps": apps, "commands": {},
       "state": "ok" if verdict == "ok" else "FAIL", "why": detail or ""}
if app:
    row["app"] = app
print(json.dumps(row, sort_keys=True))
PY
}
default_release() { if [ -n "${1:-}" ]; then app_release "$1"; else git -C "$PIN" rev-parse --short=12 HEAD 2>/dev/null || true; fi; }
send_row() {  # <branch> <head> <row-file> <verdict> <detail> — to the machine that cut the candidate
  local branch="$1" head="$2" rowfile="$3" verdict="$4" detail="$5" from rc b64
  [ -s "$rowfile" ] || die "send_row: no row file $rowfile"
  b64="$(base64 < "$rowfile" | tr -d '\n')"
  from="$(field from)"; [ -n "$from" ] || from="$ME"
  if [ "$from" = "$ME" ]; then bash "$HERE/candidate-follow.sh" row-in "$branch" "$b64"; rc=$?
  else remote "$from" bin/engine/candidate-follow.sh row-in "$branch" "$b64" >/dev/null 2>&1; rc=$?
  fi
  if [ "$rc" = 0 ]; then bash "$MARKER_DOOR" set rowsent "$head" >/dev/null; printf 'row\tsent to %s\t%s\n' "$from" "$verdict"
  else printf 'row\tnot yet sent to %s — the next tick sends it again\n' "$from"; return 1; fi
  if [ "$verdict" != ok ] && [ "$(field tries)" -ge 3 ] 2>/dev/null; then   # the arm holder hears once, at the last try
    tell_arm "$from" "candidate $branch FAILED on $ME at ${head:0:12}: $detail — nothing was moved back; read it: bash ~/ymir-runtime/bin/engine/runtime-candidate.sh show (on $ME)" || true
  fi
}
run_checks() {  # RULES/59 §3: Eir, the contracts, and each installed app's own check; the seam replaces all three
  local rc=0 c o
  if [ -n "${YMIR_CANDIDATE_CHECK:-}" ]; then timeout 900 $YMIR_CANDIDATE_CHECK; return; fi
  for c in "bin/agents/eir-doctor.sh check" "bin/ward/contracts.sh check" "bin/apps/apps.sh check --all"; do
    [ -f "$ROOT/${c%% *}" ] || continue
    o="$(timeout 900 bash "$ROOT/${c%% *}" ${c#* } 2>&1)" && printf 'pass\t%s\n' "$c" \
      || { printf 'RED\t%s\t%s\n' "$c" "$(printf '%s\n' "$o" | grep -iE 'red|fail|stale|missing|refus|need' | head -1 | grep . || printf '%s' "$o" | tail -1)"; rc=1; }
  done
  return $rc
}
tick() {
  local branch head applied tried tries rowsent app deploy out rc detail verdict
  local build_rc row_release row_units eir contracts tests apps_check apps_json app_status arun
  branch="$(marker_branch)"
  [ -n "$branch" ] || { printf 'tick\tno candidate marker\n'; return 0; }
  take_lock || { printf 'tick\tanother tick is running\n'; return 0; }
  app="$(field app)"
  bash "$MARKER_DOOR" sync "$PIN" || true           # a merged candidate clears itself; the head follows origin
  branch="$(marker_branch)"
  [ -n "$branch" ] || { printf 'tick\tthe candidate is gone or merged — nothing to follow\n'; return 0; }
  head="$(field head)"; applied="$(field applied)"; tried="$(field tried)"; tries="$(field tries)"; rowsent="$(field rowsent)"
  if [ "$applied" = "$head" ] && [ "$rowsent" = "$head" ]; then printf 'tick\ton %s at %s, row sent\n' "$branch" "${head:0:12}"; return 0; fi
  if [ "$applied" != "$head" ]; then
    if [ "$tried" = "$head" ] && [ "${tries:-0}" -ge 3 ]; then
      [ "$rowsent" = "$head" ] && { printf 'tick\t%s failed three times at %s — left alone until the head moves\n' "$branch" "${head:0:12}"; return 0; }
    else
      in_call && { printf 'tick\tdeferred: a call holds the desk\n'; return 0; }
      [ "$tried" = "$head" ] || tries=0
      bash "$MARKER_DOOR" set tried "$head" >/dev/null; bash "$MARKER_DOOR" set tries "$(( ${tries:-0} + 1 ))" >/dev/null
      build_rc=0; detail=""; app_status=""
      if [ -n "$app" ]; then
        if ! app_installed "$app"; then
          app_status="n/a"; detail="app $app is not installed on $ME — nothing to update"
        else
          if [ -n "${YMIR_CANDIDATE_APP_UPDATE:-}" ]; then
            out="$("$YMIR_CANDIDATE_APP_UPDATE" "$app" "$branch" 2>&1)"; build_rc=$?
          else
            arun="bash $ROOT/bin/apps/apps.sh update $app --ref $branch"
            [ -x "$ROOT/bin/agents/build-nice.sh" ] && arun="bash $ROOT/bin/agents/build-nice.sh -- $arun"
            out="$($arun 2>&1)"; build_rc=$?
          fi
          if [ "$build_rc" = 0 ]; then app_status="pass"; detail="app $app updated at the candidate"
          else app_status="FAIL: $(printf '%s' "$out" | tail -2 | oneline 120)"; detail="app $app update failed (rc $build_rc): $(printf '%s' "$out" | tail -2 | oneline 160)"; fi
        fi
      else
        deploy="${YMIR_CANDIDATE_DEPLOY:-bash $ROOT/bin/engine/runtime-deploy.sh}"
        [ -z "${YMIR_CANDIDATE_DEPLOY:-}" ] && [ -x "$ROOT/bin/agents/build-nice.sh" ] && deploy="bash $ROOT/bin/agents/build-nice.sh -- $deploy"
        out="$($deploy 2>&1)"; build_rc=$?
        [ "$build_rc" = 0 ] || detail="the build or flip did not prove (rc $build_rc): $(printf '%s' "$out" | tail -2 | oneline 160)"
      fi
      eir="n/a"; contracts="n/a"; tests="n/a"; apps_check="n/a"; apps_json="{}"
      if [ "$build_rc" = 0 ]; then
        out="$(run_checks 2>&1)"; rc=$?
        if [ "$rc" = 0 ]; then verdict=ok; detail="${detail:-built, flipped and checked}"; bash "$MARKER_DOOR" set applied "$head" >/dev/null
        else verdict=FAIL; detail="flipped, but the checks are red (rc $rc): $(printf '%s' "$out" | tail -2 | oneline 160)"; fi
      else
        rc=$build_rc; verdict=FAIL
      fi
      if [ -n "${YMIR_CANDIDATE_CHECK:-}" ]; then
        if [ "$rc" = 0 ]; then eir="pass"; contracts="pass"; tests="pass"; apps_check="pass"
        else eir="FAIL: candidate checks"; contracts="FAIL: candidate checks"; tests="FAIL: candidate checks"; apps_check="FAIL: candidate checks"; fi
      else
        eir="$(printf '%s\n' "$out" | awk -F'\t' '$2 ~ /eir-doctor/ { print ($1 == "pass" ? "pass" : "FAIL: " $3) }' | head -1)"
        contracts="$(printf '%s\n' "$out" | awk -F'\t' '$2 ~ /contracts\.sh/ { print ($1 == "pass" ? "pass" : "FAIL: " $3) }' | head -1)"
        apps_check="$(printf '%s\n' "$out" | awk -F'\t' '$2 ~ /apps\.sh check/ { print ($1 == "pass" ? "pass" : "FAIL: " $3) }' | head -1)"
        [ -n "$eir" ] || eir="n/a"; [ -n "$contracts" ] || contracts="n/a"; [ -n "$apps_check" ] || apps_check="n/a"
        if [ "$build_rc" = 0 ] && [ "$rc" != 0 ] \
           && ! printf '%s\n%s\n%s\n' "$eir" "$contracts" "$apps_check" | grep -q '^FAIL'; then
          apps_check="FAIL: checks exited $rc"
        fi
      fi
      if [ -n "$app" ]; then
        row_release="$(app_release "$app")"; row_units="n/a"
        apps_json="$(python3 -c 'import json,sys; print(json.dumps({sys.argv[1]: sys.argv[2]}))' "$app" "${app_status:-n/a}")"
      else
        row_release="$(git -C "$PIN" rev-parse --short=12 HEAD 2>/dev/null || true)"
        row_units="$([ "$build_rc" = 0 ] && printf '0 failed' || printf 'FAIL: %s' "$(printf '%s' "$detail" | oneline 80)")"
      fi
      make_row "$head" "$app" "$verdict" "$detail" "$row_release" "$row_units" "$eir" "$contracts" "$tests" "$apps_check" "$apps_json" > "$ROW_LOCAL"
      printf 'tick\t%s\t%s at %s — %s\n' "$verdict" "$branch" "${head:0:12}" "$detail"
      bash "$MARKER_DOOR" set rowsent "" >/dev/null
      send_row "$branch" "$head" "$ROW_LOCAL" "$verdict" "$detail"; [ "$verdict" = ok ]; return
    fi
  fi
  # applied (or given up) but the row has not arrived: send it again, never rebuild
  if [ "$applied" = "$head" ]; then
    [ -s "$ROW_LOCAL" ] || make_row "$head" "$app" ok "built, flipped and checked" "$(default_release "$app")" "0 failed" "pass" "pass" "n/a" "pass" "{}" > "$ROW_LOCAL"
    send_row "$branch" "$head" "$ROW_LOCAL" ok "built, flipped and checked"
  else
    [ -s "$ROW_LOCAL" ] || make_row "$head" "$app" FAIL "failed three times; the last tries are in this machine's groa faults" "$(default_release "$app")" "FAIL: three tries" "n/a" "n/a" "n/a" "n/a" "{}" > "$ROW_LOCAL"
    printf 'tick\t%s failed three times at %s — left alone until the head moves\n' "$branch" "${head:0:12}"
    send_row "$branch" "$head" "$ROW_LOCAL" FAIL "failed three times; the last tries are in this machine's groa faults"; return 1
  fi
}

# ── row-in ───────────────────────────────────────────────────────────────────
row_in() {
  local branch="${1:-}" data="${2:-}" json machine head state why safe
  [ -n "$branch" ] || die "row-in <branch> <row-base64|json>" 2
  if [ $# -ge 4 ]; then
    local m="$2" h="$3" v="$4"; shift 4
    data="$(python3 - "$m" "$h" "$v" "$*" <<'PY'
import json, sys
m, h, v, why = sys.argv[1:]
print(json.dumps({"machine": m, "head": h, "release": "n/a", "units": "n/a", "eir": "n/a",
                  "contracts": "n/a", "tests": "n/a", "apps_check": "n/a", "apps": {}, "commands": {},
                  "state": "ok" if v == "ok" else "FAIL", "why": why}, sort_keys=True))
PY
)"
  else
    [ -n "$data" ] || die "row-in: no row data" 2
  fi
  json="$(printf '%s' "$data" | python3 -c 'import base64,json,sys
s=sys.stdin.read().strip()
try:
    s=base64.b64decode(s, validate=True).decode()
except Exception:
    pass
json.loads(s)
print(s)')" || die "row-in: not a JSON row" 2
  IFS=$'\t' read -r machine head state why < <(printf '%s' "$json" | python3 -c 'import json,sys
r=json.load(sys.stdin)
print("\t".join(str(r.get(k,"") or "") for k in ("machine","head","state","why")))')
  [ -n "$machine" ] && [ -n "$head" ] || die "row-in: JSON row lacks machine or head" 2
  safe="$(safe_branch "$branch")"; mkdir -p "$ROWS/$safe"
  printf '%s\n' "$json" > "$ROWS/$safe/$(safe_name "$machine").json"
  case "$state" in ok|pass|green) ledger "$branch" "$machine" row-ok "$head" "$why" ;; *) ledger "$branch" "$machine" row-FAIL "$head" "$why" ;; esac
  printf 'row\t%s\t%s\t%s\n' "$machine" "${head:0:12}" "${state:-FAIL}"
}

# ── watch ────────────────────────────────────────────────────────────────────
watch() {
  local branch at m status head detail age rc=0 plan app
  branch="$(marker_branch)"
  [ -n "$branch" ] && [ -r "$LEDGER" ] || return 0
  plan="$(field plan)"; app="$(field app)"
  while IFS=$'\t' read -r at m status head detail; do
    case "$status" in enrolled|not-enrolled) ;; *) continue ;; esac
    age=$(( ( $(date -u +%s) - $(epoch_of "$at" || echo 0) ) / 60 ))
    [ "$age" -ge "$SILENT_MIN" ] || continue
    if page "runtime-candidate-silent:$m:$branch" "$m has not answered the candidate $branch in ${age} minutes (since ${at}) — on $m: $(byhand "$branch" "$plan" "$app") && bash ~/ymir-runtime/bin/engine/candidate-follow.sh tick"; then
      ledger "$branch" "$m" silent "$head" "paged after $age minutes"
    else
      printf 'page-not-delivered\truntime-candidate-silent:%s:%s\twill retry\n' "$m" "$branch"
      rc=1
    fi
  done < <(standing "$branch")
  return $rc
}

# ── fold ─────────────────────────────────────────────────────────────────────
fold() {
  local dry=0 gather ids="" id f age set sethash last cur plan branch line any_old=0 n=0
  [ "${1:-}" = --dry-run ] && dry=1
  gather="${YMIR_CANDIDATE_GATHER:-$ROOT/bin/forge/gather.sh}"
  [ -f "$gather" ] || { printf 'fold\tno gather door here\n'; return 0; }
  [ -z "$(field app)" ] || { printf 'fold\tan app candidate is active — the pin candidate is not folded now\n'; return 0; }
  cur="$(marker_branch)"
  # `finished[n]{...}:` then one `  "id","eindri/id","acclaim"` row each
  ids="$(bash "$gather" --list-finished 2>/dev/null | sed -n 's/^  "\([^"]*\)","[^"]*".*$/\1/p')"
  [ -n "$ids" ] || { printf 'fold\tno finished branch waits\n'; return 0; }
  [ -n "$cur" ] && git -C "$PIN" fetch -q origin "+refs/heads/$cur:refs/remotes/origin/$cur" "+refs/heads/main:refs/remotes/origin/main" 2>/dev/null || true
  local gstate="${GATHER_STATE:-$STATE}"
  for id in $ids; do
    n=$((n + 1))
    f="$gstate/$id.status"; age=$(( ( $(date -u +%s) - $(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || date -u +%s) ) / 60 ))
    # the pin's refs are fetched here: a release clone does not carry every finished branch
    git -C "$PIN" fetch -q origin "+refs/heads/eindri/$id:refs/remotes/origin/eindri/$id" 2>/dev/null || true
    # in the candidate already?
    if [ -n "$cur" ] && git -C "$PIN" merge-base --is-ancestor "origin/eindri/$id" "origin/$cur" 2>/dev/null; then continue; fi
    [ "$age" -ge "$FOLD_MIN" ] && any_old=1
  done
  [ "$any_old" = 1 ] || { printf 'fold\t%s finished, none waited %s minutes outside the candidate\n' "$n" "$FOLD_MIN"; return 0; }
  set="$(printf '%s\n' $ids | sort | paste -sd, -)"
  sethash="$(printf '%s' "$set" | cksum | cut -d' ' -f1)"
  if [ -r "$FOLDLAST" ]; then
    last="$(tail -1 "$FOLDLAST")"
    if [ "$(printf '%s' "$last" | cut -f2)" = "$sethash" ] && [ "$(printf '%s' "$last" | cut -f3)" != 0 ] \
       && [ $(( $(date -u +%s) - $(epoch_of "$(printf '%s' "$last" | cut -f1)" || echo 0) )) -lt 21600 ]; then
      printf 'fold\tthis set failed within 6 hours — not tried again yet\n'; return 0
    fi
  fi
  plan="$(field plan)"
  printf 'fold\t%s finished branches fold into the next candidate: %s\n' "$n" "$set"
  [ "$dry" = 0 ] || return 0
  take_lock || { printf 'fold\tanother candidate run holds the lock\n'; return 0; }
  # shellcheck disable=SC2086
  local run="bash $gather $(printf '%s ' $ids) --candidate ${plan:+--plan $plan}"
  [ -z "${YMIR_CANDIDATE_GATHER:-}" ] && [ -x "$ROOT/bin/agents/build-nice.sh" ] && run="bash $ROOT/bin/agents/build-nice.sh -- $run"
  line="$($run 2>&1)"; rc=$?
  printf '%s\t%s\t%s\n' "$(now)" "$sethash" "$rc" >>"$FOLDLAST"
  printf '%s\n' "$line" | tail -5
  if [ "$rc" != 0 ]; then
    page "runtime-candidate-fold" "folding the finished branches ($set) into the next candidate failed (rc $rc) — run: bin/forge/gather.sh --finished --candidate" \
      || printf 'page-not-delivered\truntime-candidate-fold\n' >&2
  fi
  return "$rc"
}

summary() {
  local branch ok=0 total=0 bad=0 at m status head detail
  branch="$(marker_branch)"
  [ -n "$branch" ] && [ -r "$LEDGER" ] || return 0
  while IFS=$'\t' read -r at m status head detail; do
    total=$((total + 1))
    case "$status" in row-ok) ok=$((ok + 1)) ;; row-FAIL|silent|not-enrolled) bad=$((bad + 1)) ;; esac
  done < <(standing "$branch")
  [ "$total" -gt 0 ] || return 0
  printf 'fleet rows: %s of %s ok%s\n' "$ok" "$total" "$([ "$bad" -gt 0 ] && printf ', %s need a look' "$bad")"
}

case "${1:-}" in
  enrol-fleet) shift; enrol_fleet "$@" ;;
  tick) tick; rc=$?; watch; exit "$rc" ;;
  row-in) shift; row_in "$@" ;;
  watch) watch ;;
  fold) shift; fold "$@" ;;
  summary) summary ;;
  -h|--help|"") sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; [ -n "${1:-}" ] && exit 0 || exit 2 ;;
  *) die "unknown action $1 (enrol-fleet|tick|row-in|watch|fold|summary)" 2 ;;
esac
