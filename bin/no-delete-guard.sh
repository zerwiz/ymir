#!/usr/bin/env bash
# no-delete-guard.sh — Rule 11, ENFORCED. A tracked file is never deleted.
#
# WHY (2026-10-01): the Allfather — *"we can not never ever delete a file … if we need to delete it,
# we move it into ymir home to a reference folder so we can always learn from it … if we are porting
# anything … it's always getting features lost in the porting."* RULES/11 states the law; nothing
# enforced it, which made it an intention.
#
# What this does, and does NOT do:
#   · REFUSES any commit or push that deletes a tracked file.
#   · has ONE escape — YMIR_ALLOW_DELETE="<reason>" — which is **logged** with the reason, so a
#     deletion is always deliberate, always attributable, and NEVER silent.
#   · does NOT decide what should be deleted. To retire a file, MOVE it:
#       git mv <old> $YMIR_HOME/hodd/reference/<path>   (Rule 11, and the migration path)
#
#   Wired into .git/hooks/{pre-commit,pre-push} AFTER its refusal was observed to refuse
#   (scratch repo: staged deletion -> rc=1; with a reason -> rc=0 and a log line naming the
#   files). A guard not yet seen to refuse is worse than no guard, so that came first.
#
#   bin/no-delete-guard.sh --staged        # what a pre-commit hook would ask
#   bin/no-delete-guard.sh --base main    # what CI asks: what does this range delete?
#   YMIR_ALLOW_DELETE="superseded by src/…" bin/no-delete-guard.sh --staged
set -uo pipefail

_root() {
  local d; d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [ "$d" != "/" ]; do
    [ -d "$d/.pi" ] && [ -d "$d/RULES" ] && { printf '%s' "$d"; return 0; }
    d="$(dirname "$d")"
  done
  printf '%s' "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
}
ROOT="$(_root)"
cd "$ROOT" || exit 2

MODE="${1:---staged}"
BASE="${2:-}"
case "$MODE" in
  # --name-only for the DELETED set, not a `--name-status | awk $2`: a path with a space was
  # logged as its first word (`Wed` for a file named `Wed 2026-09-30 …`), and a truncated path
  # in the deleted-on-purpose log is a record that cannot be read back (measured 2026-11-03).
  --staged)      deleted=$(git diff --cached --diff-filter=D --name-only 2>/dev/null)
                 # A merge commit is judged against its FIRST parent, so a file the merged-in side already
                 # removed reads as "deleted" by the one merging (measured 2026-11-18: merging main into a
                 # branch was refused over `.claude/skills`, which main had removed). Only a file the other
                 # parent STILL HAS is this commit's own deletion.
                 if [ -n "$deleted" ] && git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
                   kept=""
                   while IFS= read -r _f; do
                     [ -n "$_f" ] || continue
                     git cat-file -e "MERGE_HEAD:$_f" 2>/dev/null && kept="${kept}${_f}"$'\n'
                   done <<EOF_DEL
$deleted
EOF_DEL
                   deleted="${kept%$'\n'}"
                 fi ;;
  --base)        [ -n "$BASE" ] || { echo "no-delete-guard: --base needs a ref" >&2; exit 2; }
                 deleted=$(git diff --diff-filter=D --name-only "$BASE"...HEAD 2>/dev/null) ;;
  -h|--help)     sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *)             echo "usage: no-delete-guard.sh [--staged | --base <ref>]" >&2; exit 2 ;;
esac
[ -n "$deleted" ] || { printf 'no-delete-guard[1]{deleted,verdict}:\n  "0","clear"\n'; exit 0; }

# ── an app that LEFT with its history is a move, not a deletion (RULES/11, appended 2026-11-19) ──
# The registry (config/app-repos.yaml) records each app that has moved to its own repo with
# `moved: <owner>/<repo>@<sha>` — public, so CI reads the same fact the hook does. A path under that
# app's old folder (`repo: apps/<dir>`) is accepted as moved; anything else is still judged below.
# The proof that nothing was lost is bin/apps/split-ledger.py verify, run before the record is written.
REG="$ROOT/config/app-repos.yaml"
if [ -r "$REG" ]; then
  # An app's own folder (`repo: apps/<dir>`), plus any path outside apps/ that is the app's and
  # left with it (`moved_also: a, b` — e.g. the skill shelf's link into the app).
  moved_dirs="$(awk '
    function flush() { if (moved) { if (dir != "") print dir; n = split(also, a, /[, ]+/); for (i = 1; i <= n; i++) if (a[i] != "") print a[i] } }
    /^- id:/ { flush(); dir=""; also=""; moved=0 }
    /^  repo: apps\// { dir=$2 }
    /^  moved: [A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+@[0-9a-f]{7,}/ { moved=1 }
    /^  moved_also: / { sub(/^  moved_also:[ ]*/, ""); sub(/[ ]+#.*$/, ""); also=$0 }
    END { flush() }' "$REG")"
  if [ -n "$moved_dirs" ]; then
    left=""; carried=0
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      _hit=0
      while IFS= read -r _d; do
        [ -n "$_d" ] && case "$_f" in "$_d"|"$_d"/*) _hit=1 ;; esac
      done <<< "$moved_dirs"
      if [ "$_hit" = 1 ]; then carried=$((carried+1)); else left="${left}${_f}"$'\n'; fi
    done <<< "$deleted"
    deleted="${left%$'\n'}"
    [ "$carried" -gt 0 ] && printf 'no-delete-guard: %s file(s) left with their app to its own repo (config/app-repos.yaml moved:) — a move\n' "$carried" >&2
    [ -n "$deleted" ] || { printf 'no-delete-guard[1]{deleted,verdict}:\n  "0","clear — every removal is an app that moved with its history"\n'; exit 0; }
  fi
fi

# ── a generated register leaving version control is a MOVE TO THE BUILD (plan 443) ──
# FEATURES.md, the bin/ inventory indexes, the backend README and the capability register are
# built at release and never committed by a PR. Untracking them removes a derived copy, never a
# source: the generator and the tree it reads stay tracked. This is the same shape as an app that
# moved with its history — the file is not deleted from the tree, it is built from the tree.
is_generated_register() {
  # ERE: only a one-folder bin/<folder>/INDEX.md is generated; the nested collab template is not.
  [[ "$1" =~ ^(FEATURES\.md|bin/README\.md|bin/INDEX\.md|bin/[^/]+/INDEX\.md|bin/\.agents/assets/agents/capabilities\.md|\.agents/backend/README\.md|\.agents/assets/agents/capabilities\.md|\.agents/assets/agents/capabilities/[^/]+\.md)$ ]]
}
built=0; left=""
while IFS= read -r _f; do
  [ -n "$_f" ] || continue
  if is_generated_register "$_f"; then built=$((built+1)); else left="${left}${_f}"$'\n'; fi
done <<< "$deleted"
deleted="${left%$'\n'}"
if [ "$built" -gt 0 ]; then
  printf 'no-delete-guard: %s generated register(s) left version control for the release build (plan 443) — a move to the generator, never a lost source\n' "$built" >&2
fi
[ -n "$deleted" ] || { printf 'no-delete-guard[1]{deleted,verdict}:\n  "%s","clear — every removal is a generated register built at release"\n' "$built"; exit 0; }

count=$(printf '%s\n' "$deleted" | grep -c . || true)
reason="${YMIR_ALLOW_DELETE:-}"

# ── the one escape: explicit, attributed, and written down ─────────────────────
if [ -n "$reason" ]; then
  # The vault, resolved by THE resolver (ymir_home_root). The literal path this line
  # started with was one machine's layout — defaults-guard refused the file for it, rightly.
  # shellcheck source=bin/vault/hoard-lib.sh
  . "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
  _h=""
  if command -v ymir_home_root >/dev/null 2>&1; then ymir_home_root _h; fi
  LOG="${YMIR_LOG:-${_h:-${YMIR_HOME:-}}/hodd/memory/deleted-on-purpose.log}"
  mkdir -p "$(dirname "$LOG")" 2>/dev/null
  {
    printf '\n--- %s — DELETED ON PURPOSE (Rule 11 escape used)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'reason: %s\n' "$reason"
    printf 'files:\n'
    printf '%s\n' "$deleted" | sed 's/^/  - /'
  } >> "$LOG" 2>/dev/null
  printf 'no-delete-guard[2]{deleted,verdict}:\n  "%s","ALLOWED — on purpose, and LOGGED"\n' "$count"
  printf '  reason: %s\n' "$reason"
  printf '  logged: %s\n' "$LOG" >&2
  printf '  Rule 11 prefers a MOVE to hodd/reference/ — the law is that nothing is lost.\n' >&2
  exit 0
fi

# ── the refusal ──────────────────────────────────────────────────────────────
printf 'no-delete-guard[2]{deleted,verdict}:\n  "%s","REFUSED — Rule 11: files are MOVED, never deleted"\n' "$count"
printf '%s\n' "$deleted" | sed 's/^/  - /' >&2
cat >&2 <<'MSG'

  To retire a file, MOVE it — it stays in the record and in the history:

      git mv <old> $YMIR_HOME/hodd/reference/<same-shape/path>

  If a deletion is genuinely correct (a secret that leaked, a file that must never exist),
  say so out loud and it is logged, never silent:

      YMIR_ALLOW_DELETE="why, in one line" git commit …
MSG
exit 1