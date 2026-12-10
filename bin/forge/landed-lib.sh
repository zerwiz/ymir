#!/usr/bin/env bash
# landed-lib.sh — ONE answer to "is this branch already in the base?", shared by the reaper and the seat's exit.
#
# WHY (plan 403 §6.1 and §6.3). Two doors judge the same question — `bin/forge/reap.sh` (may this branch
# and its worktree be swept?) and `bin/agents/eindri-control.sh exit` (may this seat's worktree go with
# it?) — and they used to answer it two different ways: the reaper asked `merge-base --is-ancestor`
# against `origin/main`, the exit against `refs/remotes/origin/main`. Two copies of a test is two
# truths, and this house merges by SQUASH: a squashed branch is no longer an ancestor of anything, so
# both doors called landed work "unmerged" and kept it forever. Measured 2026-12-10 on `va-040`: its
# content was on `main`, its commit was not an ancestor of it.
#
# So the base and the test live here once, and both doors source this file:
#
#   landed_base <repo> [<branch>]     the full ref of the base, or exit 1. With no <branch>: the
#                                     repository's own `origin/HEAD`. NEVER a `main`/`master` guess —
#                                     a repository whose default is `preview` must be read as preview,
#                                     and one whose default cannot be resolved is refused, not guessed.
#   landed_name <ref>                 what a message calls it (`refs/remotes/origin/main` → `origin/main`)
#   landed_in <repo> <base-ref> <ref> 0 when the base holds EVERY PATCH of <ref>: ancestry first (free),
#                                     then `git cherry` empty. A squash or a rebase keeps different
#                                     SHAs and the same patches, and `git cherry` is what sees that.
#
# Sourced, never run. Every function takes the repository path first, so it works on a worktree.
#
# The honest limit: `git cherry` compares patch-ids one commit at a time, so a SINGLE-COMMIT branch
# squashed onto the base is proven landed; a many-commit branch squashed into one commit is not
# (its patches were folded together). Ancestry still catches every merge that kept the commits.
# `bin/forge/housekeeping.sh` carries the wider content test for a report; a deletion never relies
# on it, because "the files match" is not "the work is there".

landed_base() {  # <repo> [<branch>] → a verified ref on stdout, or exit 1
  local repo=$1 want=${2-} ref head
  if [ -n "$want" ]; then
    case "$want" in
      refs/*)   ref=$want ;;
      origin/*) ref="refs/remotes/$want" ;;
      *)        ref="refs/remotes/origin/$want" ;;
    esac
    git -C "$repo" rev-parse -q --verify "$ref^{commit}" >/dev/null 2>&1 || return 1
    printf '%s' "$ref"
    return 0
  fi
  head="$(git -C "$repo" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)" || head=""
  [ -n "$head" ] || return 1
  ref="refs/remotes/$head"
  git -C "$repo" rev-parse -q --verify "$ref^{commit}" >/dev/null 2>&1 || return 1
  printf '%s' "$ref"
}

landed_name() {  # <ref> → origin/<branch>
  local ref=${1-}
  printf '%s' "${ref#refs/remotes/}"
}

landed_in() {  # <repo> <base-ref> <ref> → 0 when the base holds every patch of <ref>
  local repo=$1 base=$2 ref=$3 out
  [ -n "$repo" ] && [ -n "$base" ] && [ -n "$ref" ] || return 1
  git -C "$repo" merge-base --is-ancestor "$ref" "$base" 2>/dev/null && return 0
  out="$(git -C "$repo" cherry "$base" "$ref" 2>/dev/null)" || return 1
  # `git cherry` prints one line per commit the base does not hold: '-' its patch is there, '+' it is not.
  if printf '%s\n' "$out" | grep -q '^+'; then return 1; fi
  return 0
}
