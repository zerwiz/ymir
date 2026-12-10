#!/usr/bin/env bash
# card:
#   id: reap-watch
#   does: count the worktrees and branches of the watched repositories and wake the helm once when one is over the limit; never deletes
#   when: branches piling up; too many worktrees alarm; scheduled branch count
#   run: bin/time/nornir-job-reap-watch.sh
#   effect: read, write, network
#   test: tests/test_reap_watch.sh
#   reason: the worktree-housekeeping job reports one repository's disk cost and raises no wake; this one watches a list of repositories against a limit
# end card
# nornir-job-reap-watch.sh — wake the helm once when a repository has piled up too many worktrees or branches.
#
# THIS ROW ONLY REPORTS. IT NEVER DELETES: it runs `bin/forge/reap.sh <repo> --dry-run` and nothing else.
# Sweeping is a human's `reap.sh <repo> --apply`.
#
# The repositories come from the home, one path per line (`#` comments, `~` allowed):
#   $YMIR_HOME/config/reap-repos.txt      (see config/reap-repos.txt.example)
# With no such file it watches this checkout's own repository.
#
# One wake per run, naming every repository over 20 worktrees, or over 100 local or 100 remote branches,
# with its counts and the command that would fix it. A repository under the lines is silent. A listed
# repository that cannot be read is named on stderr and the job fails: unread is not healthy.
#
# Env: YMIR_REAP_REPOS (the list file) · YMIR_REAP_MAX_WORKTREES (20) · YMIR_REAP_MAX_BRANCHES (100)
# Exit: 0 under the lines · 3 over (the wake went) · 1 a repository could not be read, or no wake could go.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-reap-watch.sh — wake the helm once when a repository has piled up too many worktrees or branches.'; exit 0 ;; esac; fi
set -u
HERE="$(dirname "${BASH_SOURCE[0]}")"; ROOT="$(readlink -f "$HERE/../..")"
REAP="$ROOT/bin/forge/reap.sh"
[ -x "$REAP" ] || { printf 'reap-watch: the door is missing at %s\n' "$REAP" >&2; exit 1; }
MAX_WT="${YMIR_REAP_MAX_WORKTREES:-20}"
MAX_BR="${YMIR_REAP_MAX_BRANCHES:-100}"

# shellcheck source=/dev/null
. "$ROOT/bin/vault/hoard-lib.sh"
ymir_home_root HOME_DIR
LIST="${YMIR_REAP_REPOS:-$HOME_DIR/config/reap-repos.txt}"
repos=()
if [ -r "$LIST" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
    [ -n "$line" ] || continue
    case "$line" in "~/"*) line="$HOME/${line#"~/"}" ;; esac
    repos+=("$line")
  done <"$LIST"
else
  repos+=("$ROOT")
fi

over=""; unread=0
for repo in "${repos[@]}"; do
  out="$(timeout 600 "$REAP" "$repo" --dry-run 2>&1)"
  counts="$(printf '%s\n' "$out" | grep '^counts: ' | tail -1)"
  if [ -z "$counts" ]; then
    printf 'reap-watch: cannot read %s: %s\n' "$repo" "$(printf '%s' "$out" | head -1)" >&2
    unread=1; continue
  fi
  wt="$(printf '%s' "$counts" | sed -n 's/.* worktrees=\([0-9]*\).*/\1/p')"
  lb="$(printf '%s' "$counts" | sed -n 's/.* local_branches=\([0-9]*\).*/\1/p')"
  rb="$(printf '%s' "$counts" | sed -n 's/.* remote_branches=\([0-9]*\).*/\1/p')"
  printf '%s\n' "$counts"
  if [ "$wt" -gt "$MAX_WT" ] || [ "$lb" -gt "$MAX_BR" ] || [ "$rb" -gt "$MAX_BR" ]; then
    over="${over:+$over ; }$repo has $wt worktrees, $lb local and $rb remote branches — see: $REAP $repo --dry-run, then --apply"
  fi
done

if [ -n "$over" ]; then
  # shellcheck source=/dev/null
  . "$ROOT/bin/agents/eindri-wake-lib.sh" || exit 1
  hoard_state_dir EINDRI_STATE
  eindri_queue_wake "branches are piling up (limits: $MAX_WT worktrees, $MAX_BR branches): $over" || exit 1
  exit 3
fi
exit "$unread"
