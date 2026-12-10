#!/usr/bin/env bash
# test_reweave_once_after_merge.sh — a merge that conflicts on woven registers finishes at once, and the
# registers are woven ONCE, from the merged tree, after it (2026-12-10).
#
# Before: the driver ran the whole generator for every conflicted INDEX.md (two minutes each on the heart),
# and git's ort merge calls drivers before it writes the merged files, so it wove the pre-merge tree.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fail=0
t() { if [ "$1" = "$2" ]; then echo "PASS: $3"; else echo "FAIL: $3 (want=$1 got=$2)"; fail=1; fi; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT
r="$d/repo"; mkdir -p "$r/bin/records" "$r/bin/gates" "$r/bin/a" "$r/.githooks"
cp "$ROOT/bin/records/regenerate-on-merge.sh" "$ROOT/bin/records/reweave-owed.sh" "$r/bin/records/"
cp "$ROOT/.githooks/post-merge" "$r/.githooks/"
# a stand-in generator: counts its runs, and weaves bin/a/INDEX.md from the merged tree's bin/a/*.sh
cat >"$r/bin/gates/inventory.sh" <<'GEN'
#!/usr/bin/env bash
echo run >>"$(git rev-parse --git-dir)/inventory-runs"
ls bin/a/*.sh | sort >bin/a/INDEX.md
ls bin/a/*.sh | wc -l >bin/INDEX.md
GEN
chmod +x "$r"/bin/gates/inventory.sh "$r"/bin/records/*.sh "$r/.githooks/post-merge"
printf 'bin/INDEX.md merge=regenerate\nbin/*/INDEX.md merge=regenerate\n' >"$r/.gitattributes"
cd "$r" || exit 1
git init -q -b main . && git config core.hooksPath .githooks
git config merge.regenerate.driver "bash bin/records/regenerate-on-merge.sh %O %A %B %L %P"
echo base >note.txt; : >bin/a/base.sh; bash bin/gates/inventory.sh; rm -f .git/inventory-runs
git add -A && git commit -qm base
git checkout -qb side; : >bin/a/side.sh; bash bin/gates/inventory.sh; echo side >note.txt; git add -A; git commit -qm side
git checkout -q main; : >bin/a/main.sh; bash bin/gates/inventory.sh; git add -A; git commit -qm main
rm -f .git/inventory-runs

git merge -q --no-edit side >/dev/null 2>&1; rc=$?
t 0 "$rc" "a merge whose only conflicts are woven registers completes"
t 1 "$(grep -c . .git/inventory-runs 2>/dev/null || echo 0)" "the generator ran exactly once, for two conflicted registers"
t "$(printf 'bin/a/base.sh\nbin/a/main.sh\nbin/a/side.sh')" "$(cat bin/a/INDEX.md)" "the register is woven from the merged tree (both sides' files)"
t yes "$(git diff --cached --name-only | grep -qx bin/a/INDEX.md && echo yes || echo no)" "the rewoven register is staged for the next commit"
t no "$([ -e .git/WEAVE_OWED ] && echo yes || echo no)" "the debt is cleared"
t 0 "$(bash bin/records/reweave-owed.sh --check >/dev/null 2>&1; echo $?)" "--check says nothing is owed"

# a non-woven conflict is still git's conflict
git commit -qm rewoven; git checkout -qb side2 HEAD~1 2>/dev/null || git checkout -qb side2
echo two >note.txt; git commit -qam two; git checkout -q main; echo one >note.txt; git commit -qam one
git merge -q --no-edit side2 >/dev/null 2>&1; rc=$?
t 1 "$rc" "a conflict in an ordinary file still stops the merge"
exit $fail
