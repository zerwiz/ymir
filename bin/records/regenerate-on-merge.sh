#!/usr/bin/env bash
# regenerate-on-merge.sh — the merge driver for WOVEN documents (Þættir, plan 174).
#
# git calls it as:  <driver> %O %A %B %L %P   (base · ours=output · theirs · marker · path)
# A woven document has no hand-kept content: the answer to any conflict is to
# WEAVE it again from the fragments the merge just combined.
#
# ONCE, AFTER THE MERGE (2026-12-10). The driver used to run the whole generator for EVERY conflicted
# woven file: inventory.sh takes about two minutes on the heart, so a merge touching six INDEX.md files
# spent 10–15 minutes here. And it wove from the wrong tree: git's `ort` merge calls drivers BEFORE it
# writes the merged files, so the generator read the pre-merge tree and the result was stale anyway
# (PR #1029, merged twice that day, came out with a stale capability register both times). Now the
# driver keeps our side at once and writes the path to <git-dir>/WEAVE_OWED; the post-merge hook runs
# bin/records/reweave-owed.sh, which weaves each owed register ONCE from the merged tree. After a merge
# that stopped on a real conflict, run `bash bin/records/reweave-owed.sh` once the merge is committed.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'regenerate-on-merge.sh — the merge driver for WOVEN documents (Þættir, plan 174).'; exit 0 ;; esac; fi
set -uo pipefail
# git hands the driver its inputs as `.merge_file_XXXXXX` temp files in the worktree root and
# unlinks them itself when the driver returns normally. A driver that is killed or interrupted
# (a gate timeout, a closed pane) leaves them behind — 18 of them at the repo root on 2026-11-12,
# when a PR merged. So the driver removes the base and theirs inputs on every way out (the output,
# %A, is git's to read and remove), and sweeps any `.merge_file_*` orphan an hour old.
_cleanup() {
  local f
  for f in "${1:-}" "${3:-}"; do
    case "$f" in */.merge_file_*|.merge_file_*) rm -f -- "$f" 2>/dev/null ;; esac
  done
  find . -maxdepth 1 -type f -name '.merge_file_??????' -mmin +60 -delete 2>/dev/null
  return 0
}
trap '_cleanup "$@"' EXIT
trap 'exit 130' INT TERM HUP
path="${5:-${3:-}}"
case "$path" in
  FEATURES.md|*/FEATURES.md|bin/README.md|*/bin/README.md|bin/INDEX.md|*/bin/INDEX.md|bin/*/INDEX.md|*/bin/*/INDEX.md|\
  .agents/backend/README.md|*/.agents/backend/README.md|\
  .agents/assets/agents/capabilities.md|*/.agents/assets/agents/capabilities.md|.agents/assets/agents/capabilities/*.md|*/.agents/assets/agents/capabilities/*.md)
    # keep our side (%A is left as it is) and owe one reweave after the merge
    gd="$(git rev-parse --git-dir 2>/dev/null)" || exit 1
    printf '%s\n' "$path" >>"$gd/WEAVE_OWED" || exit 1 ;;
  *)
    exit 1 ;;   # not a woven document — let git keep the conflict
esac
exit 0
