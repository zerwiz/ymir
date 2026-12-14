#!/usr/bin/env bash
# test_pr_seal_stale_root.sh — the seal reads merge-method.sh from its OWN tree, never from a stale BROKK_ROOT_OVERRIDE.
#
# A seat whose environment carried a stale override (an old checkout) sourced an OLD merge-method.sh: no
# delete_branch_flag ("command not found", the branch kept, and on the seat's own road the merge skipped), and no
# MERGE_GH or repo argument. Here BROKK_ROOT_OVERRIDE points at a scratch tree whose merge-method.sh is such an old
# helper — it lacks delete_branch_flag and would pick `--rebase` — and every road must still merge once, with the
# method of the real helper (--squash), with --delete-branch, and with no "command not found":
#   seal <n> --repo <r> --head <sha>   the judge's road
#   own <n> --repo <r> --head <sha>    the author's road
#   seal <n>                           the seat's own road
# Hermetic: the home, the state, the registry, gh and the ledger door are temp files this test writes.
set -u
unset YMIR_ERRAND_ID BROKK_MACHINE_STATE_DIR BROKK_STATE_OVERRIDE BROKK_DATA_OVERRIDE YMIR_DATA_DIR YMIR_MERGE_IDENTITY \
  YMIR_HOARD_LIB_LOADED SEAL_ROAD BROKK_ROOT_OVERRIDE
HERE="${BASH_SOURCE[0]%/*}"
ROOT="$(realpath "$HERE/../../..")"
SEAL="$ROOT/bin/agents/pr-seal.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }

HEAD_A=1111111111111111111111111111111111111111
# the stale tree: an old helper with no delete_branch_flag, no MERGE_GH and no repo argument
STALE="$T/stale"
mkdir -p "$STALE/bin/forge"
ln -s "$ROOT/bin/forge/check-rollup.py" "$STALE/bin/forge/check-rollup.py"
cat >"$STALE/bin/forge/merge-method.sh" <<'OLD'
# an old merge-method.sh, as a stale checkout carries it
merge_flag_for_pr() { printf '%s\n' --rebase; }
refuse_squash_of_gather() { return 0; }
OLD
export BROKK_ROOT_OVERRIDE="$STALE"

mkdir -p "$T/bin" "$T/home/hodd/identity" "$T/home/state" "$T/user" "$T/fix"
cat >"$T/home/hodd/identity/projects.yaml" <<'YAML'
projects:
  - id: direct
    posture: direct-PR
    git: {host: github.com, owner: acme, repo: direct, default_branch: main}
YAML
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
F="${FIX:?}"
case "$1 $2" in
  "api user") echo acme ;;
  "repo view") echo WRITE ;;
  "api repos/"*)
    case "$2" in
      *"pulls?state=open"*) : ;;                   # nothing stacked on the branch
      */pulls/7) echo "eindri/widget-fix main" ;;  # head and base of the PR
      *) echo "fake gh: unhandled $*" >&2; exit 1 ;;
    esac ;;
  "pr view")
    case " $* " in
      *" mergeCommit "*) echo "feedbeef00000000000000000000000000000000" ;;
      *) cat "$F/pr.json" ;;
    esac ;;
  "pr list") echo "[]" ;;
  "pr merge") printf 'MERGE %s\n' "$*" >>"$GHLOG" ;;
  *) echo "fake gh: unhandled $*" >&2; exit 1 ;;
esac
GH
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$RUNELOG"\n' >"$T/bin/runes"
chmod +x "$T/bin/gh" "$T/bin/runes"
cat >"$T/fix/pr.json" <<JSON
{"number":7,"headRefName":"eindri/widget-fix","headRefOid":"$HEAD_A","title":"widget: mend the hinge","url":"https://github.com/acme/direct/pull/7",
 "mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","isDraft":false,"labels":[],"state":"OPEN","body":"The hinge is mended.",
 "statusCheckRollup":[{"__typename":"CheckRun","name":"whole-tree","status":"COMPLETED","conclusion":"SUCCESS"}]}
JSON

export PATH="$T/bin:$PATH" HOME="$T/user" YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" \
  PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" YMIR_RUNES_DOOR="$T/bin/runes" \
  FIX="$T/fix" GHLOG="$T/gh.log" RUNELOG="$T/runes.log" \
  YMIR_FLEET_REGISTRY="$T/no-fleet.json" YMIR_OPERATOR_GITHUB=acme YMIR_NO_INJECT=1
git init -q -b eindri/widget-fix "$T/work"
cd "$T/work" || exit 1

fresh() {
  rm -rf "$T/home/state" "$GHLOG" "$RUNELOG"; mkdir -p "$T/home/state"
  printf 'window=w1:p1\nmode=direct-PR\nworktree=%s\n' "$T/work" >"$T/home/state/widget-fix.meta"
}
check() {  # <road> <output>
  local road="$1" out="$2" n
  n=$(grep -c '^MERGE' "$GHLOG" 2>/dev/null); n=${n:-0}
  [ "$n" = 1 ] && ok "$road: merges once under a stale override" || bad "$road: $n merges" "$out"
  grep -q -- '--delete-branch' "$GHLOG" 2>/dev/null && ok "$road: the merge deletes the branch" \
    || bad "$road: no --delete-branch" "$(cat "$GHLOG" 2>/dev/null)"
  grep -q -- '--squash' "$GHLOG" 2>/dev/null && ! grep -q -- '--rebase' "$GHLOG" 2>/dev/null \
    && ok "$road: the method comes from the seal's own helper, not the stale one" \
    || bad "$road: the stale helper chose the method" "$(cat "$GHLOG" 2>/dev/null)"
  printf '%s\n' "$out" | grep -q 'command not found' && bad "$road: 'command not found'" "$out" \
    || ok "$road: no 'command not found'"
}

echo "pr-seal under a stale BROKK_ROOT_OVERRIDE: every road reads the helper from its own tree"
fresh; out="$(bash "$SEAL" seal 7 --repo acme/direct --head "$HEAD_A" 2>&1)"; check "judge's road" "$out"
fresh; out="$(bash "$SEAL" own 7 --repo acme/direct --head "$HEAD_A" 2>&1)"; check "author's road" "$out"
fresh; out="$(bash "$SEAL" seal 7 2>&1)"; check "seat's road" "$out"

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
