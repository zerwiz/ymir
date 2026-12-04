#!/usr/bin/env bash
# test_delivery_queue.sh — the delivery keeper's read-only views (plan 391, phases 1 and 4).
#   prs: only kept repositories; each PR's state from GitHub's own fields; green first, with who merges
#   branches: merged → delete; closed PR → delete or reopen; fresh commits → gather; old commits → ask; open PR → left out
# Hermetic: a fake gh, a temp registry, and a temp origin with branches.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -6)"; return 0; }
mkdir -p "$T/bin"
cat >"$T/registry.yaml" <<'Y'
projects:
  - id: mine
    git: {host: github.com, owner: ada, repo: widget}
    handling: {delivery: {merger: the judge}}
  - id: kept
    git: {host: github.com, owner: acme-org, repo: kept, keep: true}
  - id: upstream
    git: {host: github.com, owner: someone-else, repo: agent}
Y
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  *"--repo ada/widget --state open"*) cat <<'J'
[{"number":1,"title":"red one","isDraft":false,"labels":[],"mergeable":"MERGEABLE","statusCheckRollup":[{"conclusion":"FAILURE"}],"updatedAt":"2026-12-01T00:00:00Z"},
 {"number":2,"title":"green one","isDraft":false,"labels":[],"mergeable":"MERGEABLE","statusCheckRollup":[{"conclusion":"SUCCESS"}],"updatedAt":"2026-12-02T00:00:00Z"},
 {"number":3,"title":"held one","isDraft":false,"labels":[{"name":"hold"}],"mergeable":"MERGEABLE","statusCheckRollup":[],"updatedAt":"2026-12-02T00:00:00Z"},
 {"number":4,"title":"conflict","isDraft":false,"labels":[],"mergeable":"CONFLICTING","statusCheckRollup":[],"updatedAt":"2026-12-02T00:00:00Z"}]
J
  ;;
  *"--repo acme-org/kept --state open"*) echo '[{"number":9,"title":"draft","isDraft":true,"labels":[],"mergeable":"MERGEABLE","statusCheckRollup":[],"updatedAt":"2026-12-02T00:00:00Z"}]' ;;
  *"--repo someone-else/agent"*) echo "FAIL: an upstream was listed" >&2; echo '[]' ;;
  *"--repo ada/demo --state all"*) echo '[{"headRefName":"closed-one","state":"CLOSED"},{"headRefName":"open-one","state":"OPEN"}]' ;;
  *) exit 1 ;;
esac
GH
chmod +x "$T/bin/gh"
Q="$ROOT/bin/forge/delivery-queue.sh"
echo "test_delivery_queue"
out="$(PATH="$T/bin:$PATH" PROJECTS_YAML="$T/registry.yaml" YMIR_OPERATOR_GITHUB=ada bash "$Q" prs 2>&1)"
printf '%s' "$out" | grep -q 'someone-else' && bad "an upstream repository was queued" "$out" || ok "only the operator's own and kept repositories are read"
printf '%s' "$out" | sed -n 2p | grep -q '"ada/widget","2","green","the judge"' && ok "green comes first and names its merger" || bad "green first" "$out"
for want in '"1","red","a fix"' '"3","held"' '"4","conflicting","a rebase"' '"acme-org/kept","9","draft"'; do
  printf '%s' "$out" | grep -qF "$want" || bad "missing $want" "$out"
done; ok "red, held, conflicting and draft are each named with what they wait on"

# branches
git init -q --bare "$T/origin.git"
git clone -q "$T/origin.git" "$T/work" 2>/dev/null
c() { git -C "$T/work" -c user.email=a@example.org -c user.name=ada commit -q --allow-empty -m "$1"; }
git -C "$T/work" checkout -q -b main; c base; git -C "$T/work" push -q origin main
git -C "$T/work" remote set-url origin "$T/origin.git"
for b in merged-one closed-one fresh-one old-one open-one; do
  git -C "$T/work" checkout -q -b "$b" main
  [ "$b" = merged-one ] || c "$b work"
  if [ "$b" = old-one ]; then GIT_COMMITTER_DATE="2026-01-01T00:00:00" git -C "$T/work" -c user.email=a@example.org -c user.name=ada commit -q --amend --allow-empty --no-edit; fi
  git -C "$T/work" push -q origin "$b"
done
git -C "$T/work" remote set-head origin main >/dev/null 2>&1
git -C "$T/work" remote set-url origin "https://github.com/ada/demo.git"
git -C "$T/work" fetch -q "$T/origin.git" '+refs/heads/*:refs/remotes/origin/*'
out="$(PATH="$T/bin:$PATH" bash "$Q" branches --repo "$T/work" 2>&1)"
printf '%s' "$out" | grep -q '"merged-one","0".*"delete — merged' && ok "a merged branch: delete" || bad "merged" "$out"
printf '%s' "$out" | grep -q '"closed-one".*"CLOSED","delete or reopen' && ok "a closed PR's branch: delete or reopen" || bad "closed" "$out"
printf '%s' "$out" | grep -q '"fresh-one","1".*"gather' && ok "fresh unmerged commits: gather" || bad "fresh" "$out"
printf '%s' "$out" | grep -q '"old-one","1".*"ask' && ok "old unmerged commits: ask the operator" || bad "old" "$out"
printf '%s' "$out" | grep -q 'open-one' && bad "a branch with an open PR was listed" "$out" || ok "a branch with an open PR is left out"
printf 'test_delivery_queue: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
