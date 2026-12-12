#!/usr/bin/env bash
# test_merge_method.sh — the merge flag follows the PR's kind (RULES/08, batch road).
ROOT="$(git rev-parse --show-toplevel)"
. "$ROOT/bin/forge/merge-method.sh"
fail=0
t() { local want="$1" got="$2" name="$3"; if [ "$got" = "$want" ]; then echo "PASS: $name"; else echo "FAIL: $name want=$want got=$got"; fail=1; fi; }
t --merge  "$(merge_flag_for yggdrasil/gather-20261112-020726 '')" "gather head branch"
t --merge  "$(merge_flag_for gather/local-sweep '')" "gather/ head branch"
t --merge  "$(merge_flag_for some/branch 'One batch, gathered by `bin/forge/gather.sh` (RULES/08)')" "gathered body"
t --squash "$(merge_flag_for eindri/fix-thing 'a plain fix')" "ordinary PR"
t --squash "$(merge_flag_for '' '')" "empty"
# merge_flag_for_pr through a stubbed gh (a declared fixture, on PATH only inside this test)
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT
printf '#!/usr/bin/env bash\n[ -n "$GH_STUB_JSON" ] || exit 1\necho "$GH_STUB_JSON"\n' >"$d/gh"; chmod +x "$d/gh"
t --merge  "$(PATH="$d:$PATH" GH_STUB_JSON='{"headRefName":"yggdrasil/gather-1","body":"x"}' merge_flag_for_pr 5)" "pr: gather head via gh"
t --squash "$(PATH="$d:$PATH" GH_STUB_JSON='{"headRefName":"eindri/x","body":null}' merge_flag_for_pr 5)" "pr: ordinary via gh, null body"
t --squash "$(PATH="$d:$PATH" GH_STUB_JSON='' merge_flag_for_pr 5)" "pr: gh failure falls back to squash"
t --merge  "$(merge_flag_for some/branch 'x' 'gather: 3 errands in one batch (b)')" "gather title"
t --merge  "$(merge_flag_for some/branch 'MERGE WITH A MERGE COMMIT — batch' '')" "merge-commit banner body"
t --squash "$(merge_flag_for eindri/x 'a plain fix' 'fix: gather the thing')" "a title that merely mentions gather"
t --merge  "$(PATH="$d:$PATH" GH_STUB_JSON='{"headRefName":"eindri/x","body":"b","title":"gather: 2 errands"}' merge_flag_for_pr 5)" "pr: gather title via gh"
PATH="$d:$PATH" GH_STUB_JSON='{"headRefName":"yggdrasil/gather-1","body":"x","title":"gather: 1"}' refuse_squash_of_gather 5 --squash >/dev/null 2>&1
t 1 "$?" "squashing a gather PR is refused"
PATH="$d:$PATH" GH_STUB_JSON='{"headRefName":"yggdrasil/gather-1","body":"x","title":"gather: 1"}' refuse_squash_of_gather 5 --merge >/dev/null 2>&1
t 0 "$?" "merging a gather PR with a merge commit is allowed"
PATH="$d:$PATH" GH_STUB_JSON='{"headRefName":"eindri/x","body":"x","title":"fix"}' refuse_squash_of_gather 5 --squash >/dev/null 2>&1
t 0 "$?" "squashing an ordinary PR is allowed"
# ── plan 410: the marker is read on the REST road too, and a stacked PR is moved before its base is deleted ──
e="$(mktemp -d)"; trap 'rm -rf "$d" "$e"' EXIT
cat >"$e/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GH_LOG"
case "$1" in
  pr) [ "${VIEW_FAILS:-0}" = 1 ] && { echo "GraphQL: Projects (classic) is being deprecated" >&2; exit 1; }; echo "$VIEW_JSON" ;;
  api)
    case "$*" in
      *"-X PATCH"*) case "$*" in *"/pulls/${PATCH_FAILS:-none} "*) exit 1 ;; esac; exit 0 ;;
      *"pulls?state=open&base="*) [ "${LIST_FAILS:-0}" = 1 ] && exit 1; printf '%s\n' ${KIDS:-} ;;
      *".head.ref + "*) [ "${REFS_FAIL:-0}" = 1 ] && exit 1; echo "feat main" ;;
      *) [ -n "${API_JSON:-}" ] || exit 1; echo "$API_JSON" ;;
    esac ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$e/gh"; export GH_LOG="$e/log"
t --merge "$(PATH="$e:$PATH" VIEW_FAILS=1 API_JSON='{"headRefName":"eindri/x","body":"MERGE WITH A MERGE COMMIT — batch","title":"t"}' merge_flag_for_pr 5)" "pr: a failed gh pr view reads the marker through the REST API"
PATH="$e:$PATH" VIEW_FAILS=1 API_JSON='{"headRefName":"eindri/x","body":"MERGE WITH A MERGE COMMIT","title":"t"}' refuse_squash_of_gather 5 --squash >/dev/null 2>&1
t 1 "$?" "the REST road's marker still refuses a squash"
PATH="$e:$PATH" VIEW_FAILS=1 API_JSON='' refuse_squash_of_gather 5 --squash >/dev/null 2>&1
t 1 "$?" "a PR neither road can read is never squashed on a guess"
PATH="$e:$PATH" VIEW_FAILS=1 API_JSON='' refuse_squash_of_gather 5 --merge >/dev/null 2>&1
t 0 "$?" "a merge commit needs no reading"
: >"$GH_LOG"
t --delete-branch "$(PATH="$e:$PATH" KIDS="6 7" delete_branch_flag 5 acme/widget 2>/dev/null)" "stacked PRs moved: the branch may be deleted"
t 2 "$(grep -c -- '-X PATCH repos/acme/widget/pulls/[67] -f base=main' "$GH_LOG")" "each stacked PR is retargeted to the merged PR's base"
t --delete-branch "$(PATH="$e:$PATH" KIDS="" delete_branch_flag 5 acme/widget 2>/dev/null)" "nothing stacked: the branch may be deleted"
t "" "$(PATH="$e:$PATH" KIDS="6 7" PATCH_FAILS=7 delete_branch_flag 5 acme/widget 2>/dev/null)" "a stacked PR that could not be moved keeps the branch"
t "" "$(PATH="$e:$PATH" LIST_FAILS=1 delete_branch_flag 5 acme/widget 2>/dev/null)" "an unread stack keeps the branch"
t "" "$(PATH="$e:$PATH" REFS_FAIL=1 delete_branch_flag 5 acme/widget 2>/dev/null)" "an unread head and base keeps the branch"
msg="$(PATH="$e:$PATH" KIDS="6" delete_branch_flag 5 acme/widget 2>&1 >/dev/null)"
case "$msg" in *"PR #6 was stacked on feat — retargeted to main"*) t ok ok "the retarget is said" ;; *) t said "$msg" "the retarget is said" ;; esac
exit $fail
