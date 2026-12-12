#!/usr/bin/env bash
# card:
#   id: local-ci
#   does: run a repository's own check commands on each open PR head and post a free GitHub commit status named local-ci
#   when: local ci; checks on a private repo; no checks reported; actions are off; commit status; run the gates for a PR
#   run: bin/forge/local-ci.sh check <owner/repo> <pr>
#   effect: read, write, network
#   test: bin/forge/tests/test_local_ci.sh
#   markers: success — N command(s) passed
#   reason: pr-open, delivery-queue and pr-body open, list or edit PRs; none runs checks or posts a commit status
# end card
# local-ci.sh — a local CI for repositories whose hosted CI is off: run the repo's own commands on
# each open PR head, and post the verdict back as a free GitHub COMMIT STATUS named `local-ci`.
#
# WHY (2026-12-12). Hosted Actions minutes are a paid feature on private repositories, and the house
# turned them off there. A private PR then carries no checks, and the seal (`bin/agents/pr-seal.sh`)
# refuses it: "no checks reported". A commit status (`POST /repos/{o}/{r}/statuses/{sha}`) is free on
# every plan and appears in `statusCheckRollup` as a StatusContext, which the seal and
# `bin/forge/check-rollup.py` already judge: `success` is green, `failure`/`error` is a refusal.
#
#   bin/forge/local-ci.sh run [--once]                  one pass over every configured repo (--once), or
#                                                       a pass every LOCAL_CI_INTERVAL seconds
#   bin/forge/local-ci.sh check <owner/repo> <pr> [--force]
#                                                       judge one PR now; --force runs and posts again
#                                                       even when its head already carries a verdict
#   bin/forge/local-ci.sh status                        the config it read, the last verdicts, the lanes
#
# The config is the operator's, in the HOME (never in this public tree): `<home>/config/local-ci.yaml`,
# resolved through bin/vault/hoard-lib.sh. The shape is `.agents/config/local-ci.yaml.example`. A home
# with no such file is not a fault: the pass says so and exits 0.
#
# For each open PR head that carries no `local-ci` status yet, a pass:
#   1 posts `pending`,
#   2 takes a heavy lane (bin/heavy-slot.sh), so a run never stands beside a build on a small machine,
#   3 fetches the head into a cached bare clone under $XDG_CACHE_HOME and checks it out into a scratch
#     worktree,
#   4 runs the repo's commands in order, each under its own timeout (a timeout is a failure),
#   5 posts `success`, or `failure` with a description naming the first command that failed.
# A head is judged ONCE: a final status (success/failure/error) on GitHub, or this machine's own done
# marker, means it is skipped — only `check --force` runs it again. A `pending` left by a pass that died
# is taken over by the next pass (passes never overlap: one lock per machine) without posting it twice.
# A run that cannot fetch the head posts nothing final; the next pass tries again.
#
# Environment (one documented default each, Rule 07):
#   LOCAL_CI_CONFIG     the config file (default <home>/config/local-ci.yaml)
#   LOCAL_CI_TIMEOUT    seconds per command when the config names none (default 900)
#   LOCAL_CI_SLOT_WAIT  seconds to wait for a heavy lane before leaving the head for the next pass (3600)
#   LOCAL_CI_INTERVAL   seconds between passes for `run` without --once (600)
#   LOCAL_CI_GIT_BASE   where repositories are cloned from (default https://github.com; a test points it at
#                       a local directory of bare repos)
#   LOCAL_CI_CONTEXT    the status context (default local-ci)
#
# Exit: 0 done (a red verdict is a verdict, not a failure of this door) · 1 a pass could not do its
# work · 2 usage.
set -uo pipefail
[ "${BASH_VERSINFO[0]:-0}" -ge 4 ] || { . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../fleet/ymir-platform.sh" && ymir_bash_floor "$@"; }

VERSION="1.0.0"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
ROOT="$(cd "$(dirname "$SELF")/../.." && pwd)"
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  . "$ROOT/bin/vault/hoard-lib.sh"; YMIR_HOARD_LIB_LOADED=1
fi

CONTEXT="${LOCAL_CI_CONTEXT:-local-ci}"
GIT_BASE="${LOCAL_CI_GIT_BASE:-https://github.com}"
DEF_TIMEOUT="${LOCAL_CI_TIMEOUT:-900}"
SLOT_WAIT="${LOCAL_CI_SLOT_WAIT:-3600}"
INTERVAL="${LOCAL_CI_INTERVAL:-600}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/ymir/local-ci"
_cfgdir=""; hoard_settings_dir _cfgdir
CONFIG="${LOCAL_CI_CONFIG:-$_cfgdir/local-ci.yaml}"
STATE=""; hoard_state_dir STATE; STATE="$STATE/local-ci"
LEDGER="$STATE/ledger.tsv"
GH="${GH:-gh}"

say()  { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }
die()  { warn "error: $*"; exit "${2:-1}"; }

usage() {
  cat <<'EOF'
local-ci — run a repo's own commands on each open PR head and post a free `local-ci` commit status.

  bin/forge/local-ci.sh run [--once]
  bin/forge/local-ci.sh check <owner/repo> <pr> [--force]
  bin/forge/local-ci.sh status
  bin/forge/local-ci.sh --help | --version

Config: <home>/config/local-ci.yaml (shape: .agents/config/local-ci.yaml.example).
A head is judged once; `check --force` judges it again. Heavy work takes a lane of bin/heavy-slot.sh.
Exit: 0 done · 1 a pass could not do its work · 2 usage.
EOF
}

slug() { printf '%s' "$1" | tr '/' '_'; }

ledger() {  # <repo> <pr> <sha> <state> <description> [seconds]
  mkdir -p "$STATE"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$3" "$4" "${6:-}" \
    "$(printf '%s' "$5" | tr '\t\n' '  ')" >>"$LEDGER"
}

# ── the config: one TSV row per command — repo, index, timeout, command ───────────────────────────
config_rows() {
  [ -r "$CONFIG" ] || return 3
  python3 - "$CONFIG" "$DEF_TIMEOUT" <<'PY'
import sys
try:
    import yaml
except ImportError:
    sys.exit("error: python3 cannot import yaml — the config cannot be read")
path, dflt = sys.argv[1], int(sys.argv[2])
doc = yaml.safe_load(open(path)) or {}
top = int(doc.get("timeout") or dflt)
bad = 0
for r in doc.get("repos") or []:
    repo = str(r.get("repo") or "").strip()
    if repo.count("/") != 1 or any(c.isspace() for c in repo):
        print(f"error: a repo entry is not owner/name: {repo!r}", file=sys.stderr); bad = 1; continue
    rt = int(r.get("timeout") or top)
    for i, c in enumerate(r.get("commands") or [], 1):
        run, t = (c.get("run"), int(c.get("timeout") or rt)) if isinstance(c, dict) else (c, rt)
        run = str(run or "").strip()
        if not run or "\t" in run or "\n" in run:
            print(f"error: {repo} command {i} is empty or spans lines", file=sys.stderr); bad = 1; continue
        print(f"{repo}\t{i}\t{t}\t{run}")
sys.exit(bad)
PY
}

repos() { config_rows | cut -f1 | awk '!seen[$0]++'; }

# ── GitHub: the open heads, the status already posted, the post ───────────────────────────────────
open_heads() {  # <repo> → "number<TAB>sha" per open PR
  local out
  out="$("$GH" pr list -R "$1" --state open --limit 100 --json number,headRefOid 2>/dev/null)" || return 1
  printf '%s' "$out" | python3 -c '
import json, sys
for p in json.load(sys.stdin) or []:
    print("%s\t%s" % (p.get("number"), p.get("headRefOid")))'
}

posted_state() {  # <repo> <sha> → the newest state of our context on that sha, or empty
  local out
  out="$("$GH" api "repos/$1/commits/$2/statuses?per_page=100" 2>/dev/null)" || return 1
  printf '%s' "$out" | CTX="$CONTEXT" python3 -c '
import json, os, sys
rows = [s for s in (json.load(sys.stdin) or []) if s.get("context") == os.environ["CTX"]]
rows.sort(key=lambda s: (s.get("created_at") or "", s.get("id") or 0), reverse=True)
print(rows[0].get("state", "") if rows else "")'
}

post() {  # <repo> <sha> <state> <description>
  local d="${4:0:140}"
  "$GH" api -X POST "repos/$1/statuses/$2" -f "state=$3" -f "context=$CONTEXT" -f "description=$d" >/dev/null 2>&1
}

done_marker() { printf '%s/done/%s/%s' "$STATE" "$(slug "$1")" "$2"; }

# ── the pass lock: passes never overlap on one machine, so a pending we find is a dead pass's ──────
LOCKDIR=""
take_lock() {
  mkdir -p "$STATE"
  LOCKDIR="$STATE/pass.lock"
  local tries=0 pid
  while ! mkdir "$LOCKDIR" 2>/dev/null; do
    pid="$(cat "$LOCKDIR/pid" 2>/dev/null || true)"
    if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
      rm -rf "$LOCKDIR"; continue
    fi
    tries=$((tries + 1))
    [ "$tries" -le "${LOCAL_CI_LOCK_WAIT:-30}" ] || { LOCKDIR=""; return 1; }
    sleep 1
  done
  printf '%s\n' "$$" >"$LOCKDIR/pid"
  trap 'release_lock' EXIT INT TERM HUP
}
release_lock() { [ -n "$LOCKDIR" ] && [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$$" ] && rm -rf "$LOCKDIR"; LOCKDIR=""; }

# ── one head ──────────────────────────────────────────────────────────────────────────────────────
judge() {  # <repo> <pr> <sha> <force:0|1>
  local repo="$1" n="$2" sha="$3" force="$4" have rc
  case "$sha" in ''|*[!0-9a-f]*) warn "skip $repo#$n: '$sha' is not a commit sha"; return 0 ;; esac
  if [ "$force" = 0 ] && [ -e "$(done_marker "$repo" "$sha")" ]; then
    say "  $repo#$n ${sha:0:12}: already judged here — $(cat "$(done_marker "$repo" "$sha")")"; return 0
  fi
  have="$(posted_state "$repo" "$sha")" || { warn "  $repo#$n ${sha:0:12}: the statuses cannot be read — left for the next pass"; return 1; }
  if [ "$force" = 0 ]; then
    case "$have" in
      success|failure|error)
        say "  $repo#$n ${sha:0:12}: already carries $CONTEXT=$have"
        mkdir -p "$(dirname "$(done_marker "$repo" "$sha")")"; printf '%s\n' "$have" >"$(done_marker "$repo" "$sha")"
        return 0 ;;
    esac
  fi
  if [ "$have" != pending ] || [ "$force" = 1 ]; then
    post "$repo" "$sha" pending "running ${CONTEXT}" || { warn "  $repo#$n: the pending status could not be posted — left for the next pass"; return 1; }
  fi
  say "  $repo#$n ${sha:0:12}: running"
  if [ "${YMIR_HEAVY_SLOT_HELD:-0}" != 1 ] && [ -x "$ROOT/bin/heavy-slot.sh" ]; then
    bash "$ROOT/bin/heavy-slot.sh" run --name "local-ci $repo#$n" --wait-max "$SLOT_WAIT" -- \
      bash "$SELF" _job "$repo" "$n" "$sha"
    rc=$?
  else
    bash "$SELF" _job "$repo" "$n" "$sha"; rc=$?
  fi
  case "$rc" in
    0) return 0 ;;
    3) warn "  $repo#$n: every heavy lane stayed held for ${SLOT_WAIT}s — left pending for the next pass"; return 0 ;;
    *) return 1 ;;
  esac
}

ensure_clone() {  # <repo> → prints the bare clone's path
  local repo="$1" bare="$CACHE/repos/$(slug "$1").git" url="$GIT_BASE/$1.git" gitc=()
  case "$GIT_BASE" in https://github.com*) gitc=(-c "credential.https://github.com.helper=" -c "credential.https://github.com.helper=!$GH auth git-credential") ;; esac
  if [ ! -d "$bare" ]; then
    mkdir -p "$CACHE/repos"
    git "${gitc[@]}" clone --quiet --bare "$url" "$bare" >/dev/null 2>&1 || return 1
  fi
  printf '%s\n' "$bare"
}

run_timeout() {  # <seconds> <command> — in the cwd, stdin closed
  local t="$1" cmd="$2" to
  to="$(command -v timeout || command -v gtimeout || true)"
  [ -n "$to" ] || { warn "error: neither timeout nor gtimeout is installed"; return 125; }
  "$to" --kill-after=15 "$t" bash -c "$cmd" </dev/null
}

job() {  # <repo> <pr> <sha> — under the heavy lane: fetch, check out, run, post
  local repo="$1" n="$2" sha="$3" bare wt log got gitc=() start rc row idx t cmd verdict desc ran=0 first=""
  case "$GIT_BASE" in https://github.com*) gitc=(-c "credential.https://github.com.helper=" -c "credential.https://github.com.helper=!$GH auth git-credential") ;; esac
  start=$(date +%s)
  mkdir -p "$STATE/logs/$(slug "$repo")"
  log="$STATE/logs/$(slug "$repo")/$sha.log"; : >"$log"
  bare="$(ensure_clone "$repo")" || { ledger "$repo" "$n" "$sha" error "the clone failed"; warn "  $repo#$n: the clone failed — left pending"; return 1; }
  if ! git "${gitc[@]}" -C "$bare" fetch --quiet origin "+refs/pull/$n/head:refs/local-ci/pr-$n" >>"$log" 2>&1; then
    ledger "$repo" "$n" "$sha" error "the fetch failed"; warn "  $repo#$n: the fetch failed — left pending"; return 1
  fi
  got="$(git -C "$bare" rev-parse "refs/local-ci/pr-$n" 2>/dev/null)"
  if [ "$got" != "$sha" ]; then
    git -C "$bare" cat-file -e "$sha^{commit}" 2>/dev/null \
      || { ledger "$repo" "$n" "$sha" error "the head moved to ${got:0:12}"; say "  $repo#$n: the head moved — the next pass judges the new one"; return 0; }
  fi
  mkdir -p "$CACHE/work"
  wt="$(mktemp -d "$CACHE/work/$(slug "$repo")-${sha:0:12}.XXXXXX")"; rmdir "$wt"
  git -C "$bare" worktree add --quiet --detach "$wt" "$sha" >>"$log" 2>&1 \
    || { ledger "$repo" "$n" "$sha" error "the worktree could not be made"; return 1; }
  verdict=success
  while IFS=$'\t' read -r row idx t cmd; do
    [ "$row" = "$repo" ] || continue
    ran=$((ran + 1))
    printf '\n== [%s] %s (timeout %ss)\n' "$idx" "$cmd" "$t" >>"$log"
    (cd "$wt" && LOCAL_CI=1 CI=1 run_timeout "$t" "$cmd") >>"$log" 2>&1
    rc=$?
    printf '== exit %s\n' "$rc" >>"$log"
    if [ "$rc" != 0 ]; then
      verdict=failure
      case "$rc" in
        124|137) first="timed out after ${t}s: $cmd" ;;
        *)       first="failed (exit $rc): $cmd" ;;
      esac
      break
    fi
  done < <(config_rows)
  git -C "$bare" worktree remove --force "$wt" >/dev/null 2>&1 || rm -rf "$wt"
  git -C "$bare" worktree prune >/dev/null 2>&1 || true
  if [ "$verdict" = success ]; then
    desc="$ran command(s) passed in $(( $(date +%s) - start ))s"
  else
    desc="$first"
  fi
  post "$repo" "$sha" "$verdict" "$desc" || { ledger "$repo" "$n" "$sha" error "the $verdict status could not be posted"; warn "  $repo#$n: the $verdict status could not be posted — left pending"; return 1; }
  mkdir -p "$(dirname "$(done_marker "$repo" "$sha")")"
  printf '%s\n' "$verdict" >"$(done_marker "$repo" "$sha")"
  ledger "$repo" "$n" "$sha" "$verdict" "$desc" "$(( $(date +%s) - start ))"
  say "  $repo#$n ${sha:0:12}: $verdict — $desc"
  return 0
}

# ── the verbs ─────────────────────────────────────────────────────────────────────────────────────
pass() {  # [repo] [pr] [force]
  local only_repo="${1:-}" only_pr="${2:-}" force="${3:-0}" rows repo n sha bad=0 found=0
  rows="$(config_rows)"; case $? in
    0) ;;
    3) say "local-ci: no config at $CONFIG — nothing to judge"; return 0 ;;
    *) warn "error: $CONFIG could not be read"; return 1 ;;
  esac
  take_lock || { say "local-ci: another pass holds $STATE/pass.lock — this one stands down"; return 0; }
  for repo in $(printf '%s\n' "$rows" | cut -f1 | awk '!seen[$0]++'); do
    [ -z "$only_repo" ] || [ "$repo" = "$only_repo" ] || continue
    found=1
    say "local-ci: $repo"
    local heads
    heads="$(open_heads "$repo")" || { warn "  $repo: the open PRs cannot be read"; bad=1; continue; }
    while IFS=$'\t' read -r n sha; do
      [ -n "$n" ] || continue
      [ -z "$only_pr" ] || [ "$n" = "$only_pr" ] || continue
      judge "$repo" "$n" "$sha" "$force" || bad=1
    done <<<"$heads"
  done
  release_lock
  [ "$found" = 1 ] || [ -z "$only_repo" ] || { warn "error: $only_repo is not in $CONFIG"; return 1; }
  return "$bad"
}

status() {
  say "local-ci $VERSION · context $CONTEXT"
  if [ -r "$CONFIG" ]; then
    say "config: $CONFIG"
    config_rows | awk -F'\t' '{printf "  %s  [%s] %s (timeout %ss)\n", $1, $2, $4, $3}'
  else
    say "config: none at $CONFIG"
  fi
  say "last verdicts (ledger $LEDGER):"
  if [ -s "$LEDGER" ]; then
    tail -n 15 "$LEDGER" | awk -F'\t' '{printf "  %s  %s#%s %s  %s  %s\n", $1, $2, $3, substr($4,1,12), $5, $7}'
  else
    say "  none yet"
  fi
  [ -x "$ROOT/bin/heavy-slot.sh" ] && bash "$ROOT/bin/heavy-slot.sh" status 2>/dev/null | sed 's/^/  /'
  return 0
}

verb="${1:-}"; [ $# -gt 0 ] && shift
case "$verb" in
  -h|--help|help) usage ;;
  --version) say "local-ci $VERSION" ;;
  run)
    once=0
    for a in "$@"; do case "$a" in --once) once=1 ;; *) usage >&2; exit 2 ;; esac; done
    if [ "$once" = 1 ]; then pass; exit $?; fi
    while :; do pass || true; sleep "$INTERVAL"; done ;;
  check)
    [ $# -ge 2 ] || { usage >&2; exit 2; }
    repo="$1" pr="$2" force=0; shift 2
    for a in "$@"; do case "$a" in --force) force=1 ;; *) usage >&2; exit 2 ;; esac; done
    case "$pr" in ''|*[!0-9]*) die "<$pr> is not a PR number" 2 ;; esac
    pass "$repo" "$pr" "$force"; exit $? ;;
  status) status ;;
  _job) job "$@"; rc=$?; [ "$rc" = 3 ] && rc=1; exit "$rc" ;;
  *) usage >&2; exit 2 ;;
esac
