#!/usr/bin/env bash
# test_project_clone_evict.sh — a clone is raised only when it is needed, and dropped only when it holds nothing
# (plan 346.2). Fixture registry, a local bare "remote"; every name is invented (RULES/04).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/records/projects.sh"
pass=0; fail=0
t() { local n="$1"; shift; if "$@"; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/u" YMIR_HOME="$T/home" YMIR_SEAT=seat-a YMIR_PROJECTS_DIR="$T/code" PROJECTS_MIN_FREE_GB=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
export GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$HOME" "$YMIR_HOME/hodd/identity"
git init -q -b main "$T/seed"; mkdir "$T/seed/app" "$T/seed/docs"
printf 'a\n' >"$T/seed/app/a"; printf 'd\n' >"$T/seed/docs/d"; printf '.env\nnode_modules/\n' >"$T/seed/.gitignore"
git -C "$T/seed" add -A; git -C "$T/seed" commit -qm one
printf 'b\n' >"$T/seed/app/b"; git -C "$T/seed" add -A; git -C "$T/seed" commit -qm two
git clone -q --bare "$T/seed" "$T/remote.git"
REG="$YMIR_HOME/hodd/identity/projects.yaml"
cat >"$REG" <<YAML
projects:
# a comment the door must keep
- id: alpha
  name: Alpha
  git:
    url: file://$T/remote.git
- id: beta
  name: Beta
  git:
    url: file://$T/remote.git
  clones:
    seat-z: /nowhere/beta
- id: delta
  name: Delta
  git:
    url: file://$T/remote.git
- id: gamma
  name: Gamma
YAML

out="$(bash "$DOOR" clone alpha 2>&1)"; rc=$?
t "clone raises the project where this seat keeps clones"  bash -c '[ "$1" -eq 0 ] && [ -f "$2/code/alpha/app/b" ]' _ "$rc" "$T"
t "the registry records the clone for this seat only"       grep -q "    seat-a: $T/code/alpha" "$REG"
t "the registry keeps its comments"                         grep -q 'a comment the door must keep' "$REG"
out="$(bash "$DOOR" clone alpha 2>&1)"
t "a second clone answers the path and clones nothing"      bash -c 'grep -qx "$1" <<<"$2"' _ "$T/code/alpha" "$out"
bash "$DOOR" clone beta --shallow >/dev/null 2>&1
t "a shallow clone holds one commit"                        [ "$(git -C "$T/code/beta" rev-list --count HEAD 2>/dev/null)" = 1 ]
bash "$DOOR" clone delta --sparse docs >/dev/null 2>&1; rc=$?
t "a sparse clone checks out only the named directory"      bash -c '[ "$1" -eq 0 ] && [ -f "$2/code/delta/docs/d" ] && [ ! -e "$2/code/delta/app/a" ]' _ "$rc" "$T"
t "a sparse clone is recorded as sparse"                    [ "$(git -C "$T/code/delta" config core.sparseCheckout 2>/dev/null)" = true ]
t "a new seat row joins the existing clones block"          bash -c 'python3 - "$1" <<PY
import sys,yaml
r=[p for p in yaml.safe_load(open(sys.argv[1]))["projects"] if p["id"]=="beta"][0]
assert set(r["clones"])=={"seat-z","seat-a"}, r["clones"]
PY' _ "$REG"
bash "$DOOR" clone gamma >/dev/null 2>&1; rc=$?
t "a row with no remote is refused"                         [ "$rc" -eq 1 ]

# eviction: every kind of work that lives only here refuses it
C="$T/code/alpha"
refused() { bash "$DOOR" evict alpha --apply >"$T/e" 2>&1; local rc=$?; [ "$rc" -eq 1 ] && [ -d "$C" ] && grep -q "$1" "$T/e"; }
printf 'x\n' >"$C/app/new";              t "an uncommitted file refuses the eviction"   refused 'uncommitted'
git -C "$C" add app/new; git -C "$C" commit -qm local; t "an unpushed commit refuses it" refused 'unpushed'
git -C "$C" push -q origin main
printf 'S=1\n' >"$C/.env";               t "an ignored file that cannot be rebuilt refuses it" refused '.env'
rm "$C/.env"; mkdir -p "$C/node_modules/x"; : >"$C/node_modules/x/f"
printf 'y\n' >>"$C/app/a"; git -C "$C" stash push -qm wip; t "a stash refuses it"        refused 'stash'
git -C "$C" stash drop -q
git -C "$C" worktree add -q "$T/wt" -b side >/dev/null 2>&1; t "a linked worktree refuses it" refused 'worktree'
git -C "$C" worktree remove "$T/wt"; git -C "$C" branch -qD side
git -C "$C" tag -a v0 -m tagged;           t "an unpushed annotated tag refuses it"      refused 'refs/tags/v0'
git -C "$C" tag -d v0 >/dev/null
git -C "$C" notes add -m note HEAD >/dev/null; t "local-only notes refuse it"           refused 'refs/notes/commits'
git -C "$C" update-ref -d refs/notes/commits
git -C "$C" update-ref refs/keep/thing HEAD; t "a custom local ref refuses it"          refused 'refs/keep/thing'
git -C "$C" update-ref -d refs/keep/thing
out="$(cd "$C" && bash "$DOOR" evict alpha --apply 2>&1)"; rc=$?
t "you are not evicted from where you stand"                bash -c '[ "$1" -eq 1 ] && [ -d "$2" ]' _ "$rc" "$C"
out="$(bash "$DOOR" evict alpha 2>&1)"
t "without --apply nothing is removed"                      bash -c '[ -d "$1" ] && grep -q "would evict" <<<"$2"' _ "$C" "$out"
bash "$DOOR" evict alpha --apply >/dev/null 2>&1
t "a clean, pushed clone is evicted (rebuildable files and all)" [ ! -e "$C" ]
t "the registry no longer claims a clone here"              bash -c '! grep -q "seat-a: $1\$" "$2"' _ "$C" "$REG"

# a clone with no remote is refused: everything in it would live only here
git -C "$T/code/beta" remote remove origin
refused_beta() { bash "$DOOR" evict beta --apply >"$T/e" 2>&1; [ $? -eq 1 ] && [ -d "$T/code/beta" ] && grep -q "$1" "$T/e"; }
t "a clone with no remote refuses eviction"                 refused_beta 'it has no remote'

printf 'passed: %d  failed: %d\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
