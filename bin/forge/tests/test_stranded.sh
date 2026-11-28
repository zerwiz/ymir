#!/usr/bin/env bash
# test_stranded.sh — the delivery keeper finds work that never reached a remote, and rescues commits.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/forge/stranded.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" ;; esac; }
lacks() { case "$2" in *"$3"*) bad "$1" ;; *) ok "$1" ;; esac; }

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
# herdr is a stand-in that reports whatever directory the test names as live
mkdir -p "$T/bin"
cat >"$T/bin/herdr" <<'SH'
#!/usr/bin/env bash
printf '{"result":{"agents":[{"agent_status":"working","cwd":"%s"}]}}' "${LIVE_DIR:-/nonexistent}"
SH
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"

git init -q --bare -b main "$T/origin.git"
git init -q -b main "$T/helm"
git -C "$T/helm" commit -q --allow-empty -m base
git -C "$T/helm" remote add origin "$T/origin.git"
git -C "$T/helm" push -q origin main
git clone -q "$T/origin.git" "$T/release"
# an errand worktree on a DETACHED head holding a commit: the shape that hid real work
git -C "$T/release" worktree add -q --detach "$T/wt-detached" origin/main
echo one >"$T/wt-detached/one"; git -C "$T/wt-detached" add one; git -C "$T/wt-detached" commit -qm "detached work"
SHA="$(git -C "$T/wt-detached" rev-parse HEAD)"
# an errand worktree with files nobody committed
git -C "$T/release" worktree add -q --detach "$T/wt-loose" origin/main
echo loose >"$T/wt-loose/loose"

run() { python3 "$DOOR" "$@" --no-records --repo "$T/release" --min-age-hours 0 2>&1; }

out="$(run list)"; rc=$?
[ "$rc" = 3 ] && ok "stranded work exits 3" || bad "stranded work exits 3 (got $rc)"
has "a commit on a detached head is found" "$out" '"commits","wt-detached",1'
has "an uncommitted worktree is found" "$out" '"uncommitted","wt-loose",1'
has "the summary counts both" "$(run summary)" "1 tip(s) hold commits on no remote, 1 worktree(s)"

out="$(python3 "$DOOR" list --no-records --repo "$T/release" 2>&1)"
lacks "a commit younger than the age floor is not judged" "$out" '"commits"'
out="$(LIVE_DIR="$T/wt-loose" run list)"
lacks "a directory with a working agent is left alone" "$out" '"uncommitted"'

BR="stranded/wt-detached-${SHA:0:9}"
has "a dry rescue names the branch" "$(run rescue --into "$T/helm")" "would     $BR"
if git -C "$T/helm" rev-parse -q --verify "refs/heads/$BR" >/dev/null; then bad "a dry rescue writes nothing"; else ok "a dry rescue writes nothing"; fi

before="$(git -C "$T/release" for-each-ref; git -C "$T/wt-loose" status --porcelain)"
out="$(run rescue --into "$T/helm" --apply)"; rc=$?
[ "$rc" = 0 ] && ok "the rescue succeeds" || bad "the rescue succeeds (got $rc)"
[ "$(git -C "$T/helm" rev-parse "refs/heads/$BR")" = "$SHA" ] && ok "the branch holds the stranded commit" || bad "the branch holds the stranded commit"
has "uncommitted files are named and left" "$out" "left      wt-loose"
[ "$(git -C "$T/release" for-each-ref; git -C "$T/wt-loose" status --porcelain)" = "$before" ] && ok "the source is untouched" || bad "the source is untouched"
[ "$(git -C "$T/origin.git" for-each-ref --format='%(refname)')" = refs/heads/main ] && ok "nothing was pushed" || bad "nothing was pushed"
has "a second rescue moves nothing" "$(run rescue --into "$T/helm" --apply)" "held      $BR"

# the same patch lands on the base through another commit: no longer stranded
git -C "$T/helm" cherry-pick "$SHA" >/dev/null && git -C "$T/helm" commit -q --amend -m "landed by another road" && git -C "$T/helm" push -q origin main
git -C "$T/release" fetch -q origin
lacks "a patch already on the base is landed" "$(run list)" '"commits"'

rm "$T/wt-loose/loose"
out="$(run list)"; rc=$?
[ "$rc" = 0 ] && ok "nothing stranded exits 0" || bad "nothing stranded exits 0 (got $rc: $out)"
[ -z "$(run summary)" ] && ok "a clean summary says nothing" || bad "a clean summary says nothing"

printf '\nstranded: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
