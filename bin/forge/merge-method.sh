#!/usr/bin/env bash
# merge-method.sh — which `gh pr merge` flag a pull request takes (RULES/08, batch road).
#
# A gathered batch (head branch `yggdrasil/gather-*`, or a body that says it was gathered by
# `bin/forge/gather.sh`) merges with a MERGE COMMIT, so each errand's history survives and git
# knows the branches are merged. Every other PR keeps --squash.
#
#   source bin/forge/merge-method.sh
#   merge_flag_for <head-ref> <body>      # pure: prints --merge or --squash
#   merge_flag_for_pr <pr> [repo]         # asks gh for the head and body; a failed ask is --squash
#
#   pr_kind_json <pr> [repo]              {headRefName, body, title}; gh pr view, else the REST API
#   delete_branch_flag <pr> [repo]        retarget every PR stacked on <pr>'s head, then print --delete-branch
#                                         (or nothing, when one could not be moved: the branch is kept)
#
# Run directly:  merge-method.sh <pr> [repo]   prints the flag.
#
# THE MARKER IS READ ON TWO ROADS (plan 410, 2026-12-11). `gh pr edit` and other GraphQL reads have failed on the
# retired Projects (classic) field, so a body edit silently did nothing and a read could come back empty. A failed
# `gh pr view` now falls back to the REST API (`gh api repos/<owner>/<repo>/pulls/<n>`), and a squash is refused when
# NEITHER road can read the PR: a gathered batch is never squashed on a guess. Body edits go through
# bin/forge/pr-body.sh, which writes and reads by REST.
#
# A STACKED PR IS MOVED BEFORE ITS BASE IS DELETED (plan 410, 2026-12-11). `gh pr merge --delete-branch` deletes the
# head branch after the merge, and GitHub CLOSES every open PR whose base was that branch. delete_branch_flag moves
# each of them onto the merged PR's own base first (REST PATCH base=), and only then asks for the delete.
# MERGE_GH names the gh door (the seal's judged road passes the real gh past the smith shim).
# A gathered batch is also named by its PR title (`gather: …`) and by the first line of its body
# (`MERGE WITH A MERGE COMMIT`), so a button or a tool that never saw the head branch still knows.
is_gather_pr() {  # <head> <body> [title]
  local head="${1-}" body="${2-}" title="${3-}"
  case "$head" in yggdrasil/gather-*|gather/*) return 0 ;; esac
  case "$title" in gather:*) return 0 ;; esac
  case "$body" in "MERGE WITH A MERGE COMMIT"*|*'gathered by `bin/forge/gather.sh`'*) return 0 ;; esac
  return 1
}

merge_flag_for() {
  local head="${1-}" body="${2-}" title="${3-}"
  is_gather_pr "$head" "$body" "$title" && { printf '%s\n' --merge; return 0; }
  case "$head" in yggdrasil/gather-*|gather/*) printf '%s\n' --merge; return 0 ;; esac
  case "$body" in *'gathered by `bin/forge/gather.sh`'*) printf '%s\n' --merge; return 0 ;; esac
  printf '%s\n' --squash
}

_mm_gh() { "${MERGE_GH:-gh}" "$@"; }
_mm_path() { if [ -n "${1-}" ]; then printf 'repos/%s' "$1"; else printf 'repos/{owner}/{repo}'; fi; }

pr_kind_json() {  # <pr> [repo] — the PR's head, body and title as JSON; exit 1 when neither road answers
  local pr="${1:?pr number}" repo="${2-}" json
  if [ -n "$repo" ]; then json="$(_mm_gh pr view "$pr" -R "$repo" --json headRefName,body,title 2>/dev/null)" || json=""
  else json="$(_mm_gh pr view "$pr" --json headRefName,body,title 2>/dev/null)" || json=""; fi
  if [ -z "$json" ]; then
    json="$(_mm_gh api "$(_mm_path "$repo")/pulls/$pr" \
      --jq '{headRefName: .head.ref, body: (.body // ""), title: (.title // "")}' 2>/dev/null)" || json=""
  fi
  [ -n "$json" ] || return 1
  printf '%s\n' "$json"
}

merge_flag_for_pr() {
  local pr="${1:?pr number}" repo="${2-}" head body title json
  json="$(pr_kind_json "$pr" "$repo")" || json=""
  [ -n "$json" ] || { printf '%s\n' --squash; return 0; }
  head="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("headRefName",""))' 2>/dev/null)"
  body="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("body","") or "")' 2>/dev/null)"
  title="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("title","") or "")' 2>/dev/null)"
  merge_flag_for "$head" "$body" "$title"
}

# refuse_squash_of_gather <pr> <flag> [repo] — exit 1 (and say why) when a gathered batch is about
# to be squashed. The merge doors call it on the flag they are about to pass, so a changed default
# or a forced flag can never squash a batch (PR #688 was squashed by the button: never again).
refuse_squash_of_gather() {
  local pr="${1:?pr number}" flag="${2-}" repo="${3-}" want
  [ "$flag" = --squash ] || return 0
  if ! pr_kind_json "$pr" "$repo" >/dev/null; then
    printf 'refused: PR #%s could not be read (gh pr view and the REST API both failed) — a squash is never chosen on a guess, because a gathered batch would lose its history\n' "$pr" >&2
    return 1
  fi
  want="$(merge_flag_for_pr "$pr" "$repo")"
  [ "$want" = --merge ] || return 0
  printf 'refused: PR #%s is a gathered batch — MERGE WITH A MERGE COMMIT; a squash erases each errand'"'"'s history\n' "$pr" >&2
  return 1
}

# retarget_stacked <pr> [repo] — every OPEN PR whose base is <pr>'s head branch is moved onto <pr>'s base. Exit 0 when
# nothing is left stacked on the branch; 1 when the stack could not be read or a PR could not be moved.
retarget_stacked() {
  local pr="${1:?pr number}" repo="${2-}" path refs head base kids k rc=0
  path="$(_mm_path "$repo")"
  refs="$(_mm_gh api "$path/pulls/$pr" --jq '.head.ref + " " + .base.ref' 2>/dev/null)" || refs=""
  head="${refs%% *}"; base="${refs#* }"
  if [ -z "$refs" ] || [ -z "$head" ] || [ -z "$base" ] || [ "$head" = "$refs" ]; then
    printf 'stack: the head and base of PR #%s could not be read — its branch is kept\n' "$pr" >&2
    return 1
  fi
  kids="$(_mm_gh api "$path/pulls?state=open&base=$head&per_page=100" --jq '.[].number' 2>/dev/null)" || {
    printf 'stack: the PRs stacked on %s could not be read — the branch is kept, so none of them is closed\n' "$head" >&2
    return 1
  }
  for k in $kids; do
    case "$k" in ''|*[!0-9]*) continue ;; esac
    if _mm_gh api -X PATCH "$path/pulls/$k" -f base="$base" >/dev/null 2>&1; then
      printf 'stack: PR #%s was stacked on %s — retargeted to %s before the branch is deleted\n' "$k" "$head" "$base" >&2
    else
      printf 'stack: PR #%s is stacked on %s and could not be retargeted — the branch is kept, so GitHub does not close it\n' "$k" "$head" >&2
      rc=1
    fi
  done
  return "$rc"
}

# delete_branch_flag <pr> [repo] — prints --delete-branch only when nothing is left stacked on the head branch.
delete_branch_flag() {
  retarget_stacked "$@" && printf '%s\n' --delete-branch
  return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  # the PR road speaks to the forge that holds the repository (Forgejo or GitHub)
  . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/forge-lib.sh" 2>/dev/null || true
  [ $# -ge 1 ] || { echo "usage: merge-method.sh <pr> [repo]" >&2; exit 2; }
  merge_flag_for_pr "$@"
fi
