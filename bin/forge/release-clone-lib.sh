#!/usr/bin/env bash
# release-clone-lib.sh — a RELEASE is not the project (2026-12-14). Sourced by the doors that read errand
# branches (bin/forge/gather.sh, bin/forge/gather-notice.sh).
#
# Run from the pin (~/ymir-runtime -> releases/<sha>), a door that takes its own checkout as "the repository"
# reads a clone made to RUN: it holds no eindri/<id> branch, so every errand read "no local branch". These
# helpers say whether a checkout is a release and find the project clone on this machine that shares its
# origin: the caller's own working tree first, then the registry's clone (bin/agents/project-target.sh).
#
#   release_clone_is_release <dir>            -> exit 0 when <dir> is a release (.release-proved/.release-adopted)
#   release_clone_origin <dir>                -> its origin url, without .git
#   release_clone_for <release> <code-root>   -> the project clone's path, or exit 1
#
# A sourced library: it defines functions and runs nothing.

release_clone_is_release() { [ -f "$1/.release-proved" ] || [ -f "$1/.release-adopted" ]; }

release_clone_origin() { git -C "$1" remote get-url origin 2>/dev/null | sed -E 's#\.git$##; s#/+$##'; }

release_clone_for() {  # <release> <code-root> — the project clone with the same origin, or nothing
  local rel=$1 code=${2:-$1} want top name cand reg=""
  want="$(release_clone_origin "$rel")"; [ -n "$want" ] || return 1
  top="$(git -C "$PWD" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && top="$(dirname "$top")" || top=""
  name="${want##*/}"
  # the registry is asked from / so a directory that happens to share the project's name is never taken as a path
  [ -r "$code/bin/agents/project-target.sh" ] \
    && reg="$(cd / && bash "$code/bin/agents/project-target.sh" resolve "$name" 2>/dev/null | awk -F'\t' '$1=="clone"{print $2}')"
  for cand in "$top" "$reg"; do
    [ -n "$cand" ] && [ -d "$cand" ] || continue
    release_clone_is_release "$cand" && continue
    [ "$(release_clone_origin "$cand")" = "$want" ] || continue
    printf '%s' "$cand"; return 0
  done
  return 1
}
