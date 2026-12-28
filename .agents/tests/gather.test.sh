#!/usr/bin/env bash
# Unit tests for bin/forge/gather.sh — the batch road (RULES/08, appended 2026-11-12).
#
# The Allfather's word: errands sent out together commit on their own branches and never push;
# the helm merges them locally into ONE push and ONE PR, so everybody goes through the gates.
# These tests build a scratch repository with a bare `origin`, three errand branches and one
# helm branch, and prove: --dry-run merges nothing; --list-finished/--finished pick only the
# acclaimed-but-unpushed errands; a conflict stops naming the branch and its files and
# --continue resumes after the helm resolves it; a refusing gate stops the batch; and the full
# road pushes one branch, opens one PR (through a stand-in pr-open.sh), and marks each errand.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

ORIGIN="$TMP/origin.git"
REPO="$TMP/repo"
STATE="$TMP/state"
mkdir -p "$STATE"
git init -q --bare -b main "$ORIGIN"
git init -q -b main "$REPO"
git -C "$REPO" config user.email t@t
git -C "$REPO" config user.name t
git -C "$REPO" remote add origin "$ORIGIN"

mkdir -p "$REPO/bin/forge" "$REPO/.pi" "$REPO/RULES" "$REPO/docs"
cp "$ROOT/bin/forge/gather.sh" "$ROOT/bin/forge/yggdrasil.sh" "$ROOT/bin/forge/warden-lib.sh" "$ROOT/bin/forge/github-reach-lib.sh" "$ROOT/bin/forge/release-clone-lib.sh" "$REPO/bin/forge/"
# The warden law is the real library; only its two outside answers are stood in, so the test never
# reads this machine's fleet registry or asks GitHub who it is: a policy reader that names a scratch
# machine and claims the scratch repository, and a `gh` that answers `api user`.
cat >"$TMP/policy.py" <<'EOF'
import sys
verb = sys.argv[1] if len(sys.argv) > 1 else ""
if verb in ("name", "heart"):
    print("scratch")
elif verb == "get":
    print(sys.argv[sys.argv.index("--default") + 1] if "--default" in sys.argv else "")
EOF
mkdir -p "$TMP/shim"
printf '#!/usr/bin/env bash\n[ "$1 $2" = "api user" ] && { echo scratch-login; exit 0; }\nexit 1\n' >"$TMP/shim/gh"
chmod +x "$TMP/shim/gh"
export WARDEN_POLICY="$TMP/policy.py" PATH="$TMP/shim:$PATH"
# A stand-in PR door: prints a URL and records that it was called once.
cat >"$REPO/bin/forge/pr-open.sh" <<'EOF'
#!/usr/bin/env bash
echo called >> "$GATHER_TEST_PRLOG"
echo "https://example.invalid/pull/1"
EOF
printf 'shared line\n' > "$REPO/docs/shared.md"
# a stand-in generated-register generator: the batch must regenerate and re-read instead of reporting
# an empty conflict (P-0040 / plan 443).
mkdir -p "$REPO/bin/gates"
cat > "$REPO/bin/gates/registers.sh" <<'REGEN'
#!/usr/bin/env bash
printf 'merged generated register\n' > bin/README.md
REGEN
chmod +x "$REPO/bin/gates/registers.sh"
printf 'base generated\n' > "$REPO/bin/README.md"
printf '.yggdrasil/\n' > "$REPO/.gitignore"
git -C "$REPO" add -A >/dev/null
git -C "$REPO" commit -qm base
git -C "$REPO" push -q origin main

branch() {  # <name> <file> <text>
  git -C "$REPO" checkout -q -b "$1" main
  printf '%s\n' "$3" > "$REPO/$2"
  git -C "$REPO" add -A >/dev/null
  git -C "$REPO" commit -qm "$1"
  git -C "$REPO" checkout -q main
}
branch eindri/alpha docs/alpha.md "alpha"
branch eindri/beta  docs/beta.md  "beta"
branch hoenir/helm-test docs/helm.md "helm"
branch eindri/pushed docs/pushed.md "pushed"
printf 'working: x\ndone: committed on eindri/alpha (not pushed): alpha page\n' > "$STATE/alpha.status"
printf 'done: committed on eindri/beta (not pushed): beta page\n' > "$STATE/beta.status"
printf 'done: opened PR https://example.invalid/pull/9\n' > "$STATE/pushed.status"
printf 'working: still forging\n' > "$STATE/busy.status"

GATE="$TMP/gate.sh"
printf '#!/usr/bin/env bash\ncat >/dev/null\necho gate-ran >> %s/gate.log\nexit 0\n' "$TMP" > "$GATE"
export GATHER_REPO="$REPO" GATHER_STATE="$STATE" GATHER_SKIP_WELL=1 GATHER_GATES="$GATE" \
       GATHER_TEST_PRLOG="$TMP/pr.log" GATHER_HOUSE=h GATHER_FLEET=f
G="$REPO/bin/forge/gather.sh"

# ── --list-finished picks only acclaimed, unpushed errands ──────────────────
out="$(bash "$G" --list-finished 2>&1)"
case "$out" in *'"alpha"'*'"beta"'*) ok "--list-finished names alpha and beta" ;; *) bad "--list-finished missed an errand: $out" ;; esac
case "$out" in *'"pushed"'*|*'"busy"'*) bad "--list-finished named an errand that pushed or is still working" ;; *) ok "a pushed or working errand is not finished" ;; esac

# ── --dry-run merges nothing ────────────────────────────────────────────────
out="$(bash "$G" --finished hoenir/helm-test --dry-run 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "--dry-run exits 0" || bad "--dry-run exited $rc: $out"
case "$out" in *eindri/alpha*) case "$out" in *eindri/beta*) case "$out" in *hoenir/helm-test*) ok "--dry-run lists the errands and the helm branch" ;; *) bad "--dry-run lacks the helm branch" ;; esac ;; *) bad "--dry-run lacks beta" ;; esac ;; *) bad "--dry-run lacks alpha: $out" ;; esac
[ -d "$REPO/.yggdrasil" ] && [ -n "$(ls "$REPO/.yggdrasil" 2>/dev/null)" ] && bad "--dry-run made a worktree" || ok "--dry-run made no worktree"

# ── an unknown branch is refused ────────────────────────────────────────────
bash "$G" nosuch --no-pr >/dev/null 2>&1 && bad "a missing branch was gathered" || ok "a missing branch is refused"

# ── the full road: one push, one PR, every errand marked ────────────────────
out="$(bash "$G" alpha beta hoenir/helm-test 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "the batch gathers" || bad "the batch failed ($rc): $out"
[ "$(grep -c gate-ran "$TMP/gate.log" 2>/dev/null)" = 1 ] && ok "the gates ran exactly once" || bad "the gates ran $(grep -c gate-ran "$TMP/gate.log" 2>/dev/null) times"
[ "$(grep -c called "$TMP/pr.log" 2>/dev/null)" = 1 ] && ok "one PR was opened" || bad "the PR door was called $(grep -c called "$TMP/pr.log" 2>/dev/null) times"
pushed="$(git --git-dir="$ORIGIN" for-each-ref --format='%(refname:short)' refs/heads/yggdrasil/ | grep -c .)"
[ "$pushed" = 1 ] && ok "one branch was pushed" || bad "$pushed branches were pushed"
pb="$(git --git-dir="$ORIGIN" for-each-ref --format='%(refname:short)' refs/heads/yggdrasil/ | head -1)"
for f in alpha beta helm; do
  git --git-dir="$ORIGIN" cat-file -e "$pb:docs/$f.md" 2>/dev/null && ok "the pushed branch carries $f" || bad "the pushed branch lacks $f"
done
git --git-dir="$ORIGIN" log --format=%s "$pb" | grep -q 'gather: eindri/alpha — committed on eindri/alpha (not pushed): alpha page' \
  && ok "the merge commit carries the acclaim" || bad "the merge commit lacks the acclaim"
tail -1 "$STATE/alpha.status" | grep -q '^done: shipped in PR https://example.invalid/pull/1' && ok "alpha is marked shipped" || bad "alpha not marked"
tail -1 "$STATE/beta.status" | grep -q '^done: shipped in PR' && ok "beta is marked shipped" || bad "beta not marked"
[ -z "$(bash "$G" --list-finished | tail -n +2)" ] && ok "a shipped errand is not gathered twice" || bad "a shipped errand is still listed as finished"
[ "$(git --git-dir="$ORIGIN" rev-parse main)" = "$(git -C "$REPO" rev-parse main)" ] && ok "main itself was not touched" || bad "main moved"

# ── a conflict stops, names the branch and file, and --continue resumes ────
branch eindri/c1 docs/shared.md "one side"
branch eindri/c2 docs/shared.md "other side"
branch eindri/c3 docs/c3.md "after"
: > "$TMP/gate.log"
out="$(bash "$G" c1 c2 c3 --no-pr 2>&1)"; rc=$?
[ "$rc" = 3 ] && ok "a conflict exits 3" || bad "a conflict exited $rc: $out"
case "$out" in *eindri/c2*docs/shared.md*) ok "the conflict names the branch and the file" ;; *) bad "the conflict report is wrong: $out" ;; esac
batch="$(printf '%s\n' "$out" | sed -n 's/^gather: batch \([^ ]*\) in .*/\1/p')"
[ -n "$batch" ] && [ "yggdrasil/$batch" != "$pb" ] && ok "a second batch has its own name, even inside the same second" || bad "the second batch has no name of its own: '$batch'"
wt="$(grep '^worktree=' "$STATE/gather/$batch.manifest" | cut -d= -f2-)"
bash "$G" --continue "$batch" --no-pr >/dev/null 2>&1 && bad "--continue went on with conflicts unresolved" || ok "--continue refuses while conflicts remain"
printf 'both sides\n' > "$wt/docs/shared.md"
git -C "$wt" add docs/shared.md && git -C "$wt" -c rerere.enabled=false commit -q --no-edit >/dev/null 2>&1
out="$(bash "$G" --continue "$batch" --no-pr 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "--continue finishes the batch" || bad "--continue failed ($rc): $out"
[ -f "$wt/docs/c3.md" ] && ok "the branch after the conflict was merged" || bad "c3 was not merged after the conflict"
[ "$(grep -c gate-ran "$TMP/gate.log")" = 1 ] && ok "the gates ran once for the resumed batch" || bad "gates ran $(grep -c gate-ran "$TMP/gate.log") times"

# ── a generated-register conflict is regenerated, re-read and committed (P-0040, plan 443) ──
branch eindri/g1 bin/README.md "g1 generation"
branch eindri/g2 bin/README.md "g2 generation"
: > "$TMP/gate.log"
out="$(bash "$G" g1 g2 --no-pr 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a generated-only conflict is regenerated and the batch completes" || bad "a generated-only conflict failed ($rc): $out"
case "$out" in *"clean after regeneration"*) ok "the batch says clean after regeneration" ;; *) bad "the batch did not say clean after regeneration: $out" ;; esac
case "$out" in *"conflict["*|*"files=\'\'"*) bad "a generated-only conflict was reported as a conflict: $out" ;; *) ok "a generated-only conflict is not reported as an empty conflict" ;; esac
gw="$(ls -dt "$REPO"/.yggdrasil/gather-* 2>/dev/null | head -1)"
[ -n "$gw" ] && grep -q 'merged generated register' "$gw/bin/README.md" 2>/dev/null && ok "the regenerated register is from the merged tree" || bad "the merged generated register was not regenerated"
[ "$(grep -c gate-ran "$TMP/gate.log" 2>/dev/null)" = 1 ] && ok "the gates ran once after the regenerated merge" || bad "gates ran $(grep -c gate-ran "$TMP/gate.log" 2>/dev/null) times after regeneration"

# ── a refusing gate stops the batch before any push ─────────────────────────
printf '#!/usr/bin/env bash\ncat >/dev/null\nexit 1\n' > "$GATE"
branch eindri/d1 docs/d1.md "d1"
before="$(git --git-dir="$ORIGIN" for-each-ref refs/heads | wc -l)"
bash "$G" d1 >/dev/null 2>&1 && bad "a refused gate still shipped" || ok "a refusing gate stops the batch"
[ "$(git --git-dir="$ORIGIN" for-each-ref refs/heads | wc -l)" = "$before" ] && ok "nothing was pushed past a refusing gate" || bad "a branch was pushed past a refusing gate"

# ── the signature is never invented ─────────────────────────────────────────
printf '#!/usr/bin/env bash\ncat >/dev/null\nexit 0\n' > "$GATE"
branch eindri/e1 docs/e1.md "e1"
GATHER_HOUSE= GATHER_FLEET= bash "$G" e1 >/dev/null 2>&1 && bad "a PR was opened with no house/fleet" || ok "no house/fleet is a refusal, never a guess"

# ── a hook that stops a clean merge is not called a conflict (register P-0040) ──
branch eindri/h1 docs/h1.md "h1"
hooks="$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)/hooks"; mkdir -p "$hooks"
printf '#!/bin/sh\necho "hook: regenerate the index first"\nexit 1\n' >"$hooks/pre-merge-commit"; chmod +x "$hooks/pre-merge-commit"
out="$(bash "$G" h1 --no-pr 2>&1)"; rc=$?
rm -f "$hooks/pre-merge-commit"
[ "$rc" = 3 ] && ok "a hook-stopped merge exits 3" || bad "a hook-stopped merge exited $rc: $out"
case "$out" in *'conflict['*) bad "a clean merge stopped by a hook was called a conflict: $out" ;; *) ok "it is not called a conflict" ;; esac
case "$out" in *"hook: regenerate the index first"*) ok "the hook's own words are shown" ;; *) bad "the hook's words are lost: $out" ;; esac

# ── run from the pin: a release is never taken as the project (2026-12-14) ──
# A release is a clone made to RUN: it carries .release-proved and none of the errand branches. Run from it
# with no GATHER_REPO, the gather must find the project clone (here: the caller's own working tree), or refuse
# and name the release — never say "no local branch eindri/<id>" for a branch the clone holds.
branch eindri/r1 docs/r1.md "r1"
REL="$TMP/release"
git clone -q "$ORIGIN" "$REL"
date > "$REL/.release-proved"
out="$(cd "$REPO" && env -u GATHER_REPO bash "$REL/bin/forge/gather.sh" r1 --dry-run 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *eindri/r1*) true ;; *) false ;; esac \
  && ok "from the pin, the caller's clone is the project (eindri/r1 found)" || bad "from the pin, the clone was not found ($rc): $out"
case "$out" in *"no local branch"*) bad "from the pin, the release was read as the project: $out" ;; *) ok "from the pin, no 'no local branch' for a branch the clone holds" ;; esac
out="$(cd "$TMP" && env -u GATHER_REPO bash "$REL/bin/forge/gather.sh" r1 --dry-run 2>&1)"; rc=$?
[ "$rc" = 1 ] && case "$out" in *"$REL is a release"*GATHER_REPO*) true ;; *) false ;; esac \
  && ok "with no clone to find, the release is refused by name" || bad "no clone: expected a named refusal ($rc): $out"

# ── only the proven head ships, and it is gated once ──
printf '#!/usr/bin/env bash\ncat >/dev/null\necho gate-ran >> %s/gate.log\n' "$TMP" >"$GATE"
branch eindri/x1 docs/x1.md "x1"
: >"$TMP/gate.log"
out="$(bash "$G" x1 --no-pr 2>&1)"
batch="$(printf '%s\n' "$out" | sed -n 's/^gather: batch \([^ ]*\) in .*/\1/p')"
wt="$(grep '^worktree=' "$STATE/gather/$batch.manifest" | cut -d= -f2-)"
proven="$(git -C "$wt" rev-parse HEAD)"
bash "$G" --continue "$batch" --no-pr >/dev/null 2>&1
[ "$(grep -c gate-ran "$TMP/gate.log")" = 1 ] && ok "a head that passed the gates is not gated again" || bad "gated $(grep -c gate-ran "$TMP/gate.log") times"
git -C "$wt" commit -q --allow-empty -m moved
before="$(git --git-dir="$ORIGIN" for-each-ref refs/heads | wc -l)"; prs="$(grep -c called "$TMP/pr.log")"
out="$(GATHER_EXPECT_HEAD="$proven" bash "$G" --continue "$batch" 2>&1)"; rc=$?
[ "$rc" = 5 ] && ok "a moved head exits 5" || bad "a moved head exited $rc: $out"
[ "$(git --git-dir="$ORIGIN" for-each-ref refs/heads | wc -l)" = "$before" ] && [ "$(grep -c called "$TMP/pr.log")" = "$prs" ] \
  && ok "a moved head pushes nothing and opens no PR" || bad "a moved head shipped"

# ── a repository with no forge scripts: the house's doors act on IT, never on the house ──
HOUSE_DIR="$TMP/house"; OTHER="$TMP/other"
mkdir -p "$HOUSE_DIR/bin/forge"
for f in gather.sh yggdrasil.sh warden-lib.sh github-reach-lib.sh release-clone-lib.sh forge-lib.sh pr-open.sh pr-patterns.sh pr-body.sh maker-names.py; do
  cp "$ROOT/bin/forge/$f" "$HOUSE_DIR/bin/forge/"
done
git init -q -b main "$HOUSE_DIR"; git -C "$HOUSE_DIR" remote add origin "$TMP/house-origin.git"
git init -q --bare -b main "$TMP/other-origin.git"; git init -q -b main "$OTHER"
git -C "$OTHER" remote add origin "$TMP/other-origin.git"
git -C "$OTHER" config user.email t@t; git -C "$OTHER" config user.name t
printf '.yggdrasil/\n' >"$OTHER/.gitignore"; git -C "$OTHER" add .gitignore; git -C "$OTHER" commit -qm base; git -C "$OTHER" push -q origin main
git -C "$OTHER" checkout -q -b eindri/o1; echo o >"$OTHER/o.txt"; git -C "$OTHER" add o.txt; git -C "$OTHER" commit -qm o1; git -C "$OTHER" checkout -q main
cat >"$TMP/shim/gh" <<P
#!/usr/bin/env bash
case "\$1 \$2" in
  "api user") echo scratch-login ;;
  "pr create") echo "\$(git rev-parse --show-toplevel)|\$(git branch --show-current)|\$(git remote get-url origin)" >"$TMP/created"
    while [ \$# -gt 0 ]; do [ "\$1" = --body-file ] && cp "\$2" "$TMP/body"; shift; done
    echo https://github.com/o/r/pull/7 ;;
  "pr view") cat "$TMP/body" ;;
  *) exit 1 ;;
esac
P
out="$(GATHER_REPO="$OTHER" bash "$HOUSE_DIR/bin/forge/gather.sh" o1 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a repository with no forge scripts gathers and opens its PR" || bad "foreign repository ($rc): $out"
IFS='|' read -r at on_branch origin <"$TMP/created"
case "$at" in "$OTHER"/.yggdrasil/gather-*) ok "the PR is opened from the gathered checkout" ;; *) bad "the PR was opened from $at" ;; esac
case "$on_branch" in yggdrasil/gather-*) ok "on the batch branch" ;; *) bad "on branch $on_branch" ;; esac
[ "$origin" = "$TMP/other-origin.git" ] && ok "in the gathered repository, not the house" || bad "origin was $origin"

printf '\n%s\n' "----------------------------------------"
if [ "$fail" = 0 ]; then printf 'gather.test.sh: all passed\n'; else printf 'gather.test.sh: FAILED\n' >&2; fi

# ── the candidate round: pushed, this machine marked, no PR, no errand called shipped (plan 434) ──
mkdir -p "$REPO/bin/engine"
printf '#!/usr/bin/env bash\necho "$@" >> "%s/enrol.log"\n' "$TMP" >"$REPO/bin/engine/runtime-candidate.sh"
printf '#!/usr/bin/env bash\necho "$@" >> "%s/enrol-fleet.log"\n' "$TMP" >"$REPO/bin/engine/candidate-follow.sh"
git -C "$REPO" add bin/engine >/dev/null; git -C "$REPO" commit -qm door; git -C "$REPO" push -q origin main
branch eindri/gamma docs/gamma.md "gamma"
printf 'done: committed on eindri/gamma (not pushed): gamma page\n' > "$STATE/gamma.status"
: > "$GATHER_TEST_PRLOG"
out="$(GATHER_HOUSE= GATHER_FLEET= YMIR_CANDIDATE_ME=scratch bash "$G" gamma --candidate --plan 434 2>&1)"; rc=$?
cb="$(git -C "$ORIGIN" for-each-ref --format='%(refname:short)' 'refs/heads/yggdrasil/gather-*' | tail -1)"
[ "$rc" = 0 ] && [ -n "$cb" ] && ok "--candidate pushes the batch branch without a PR signature" || bad "--candidate rc=$rc: $out"
[ ! -s "$GATHER_TEST_PRLOG" ] && ok "--candidate opens no pull request" || bad "--candidate opened a PR"
grep -q 'enrol yggdrasil/gather-.* --head .* --from scratch .*--plan 434' "$TMP/enrol.log" 2>/dev/null && ok "this machine is marked with its cutter address" || bad "no enrol: $out"
grep -q 'enrol-fleet yggdrasil/gather-.* --head .* --plan 434' "$TMP/enrol-fleet.log" 2>/dev/null && ok "the fleet is marked from the same cut" || bad "no enrol-fleet: $out"
grep -q 'shipped' "$STATE/gamma.status" && bad "a candidate errand was called shipped" || ok "no errand is called shipped"

# ── an app's candidate: gather.sh names the app so the tick updates it with --ref (plan 434 step 7) ──
APPORIGIN="$TMP/app-origin.git"; APPREPO="$TMP/app-repo"
git init -q --bare -b main "$APPORIGIN"; git init -q -b main "$APPREPO"
git -C "$APPREPO" config user.email t@t; git -C "$APPREPO" config user.name t
git -C "$APPREPO" remote add origin "$APPORIGIN"
printf '.yggdrasil/\n' >"$APPREPO/.gitignore"; git -C "$APPREPO" add .gitignore; git -C "$APPREPO" commit -qm base; git -C "$APPREPO" push -q origin main
git -C "$APPREPO" checkout -q -b eindri/ta; echo a >"$APPREPO/a.txt"; git -C "$APPREPO" add a.txt; git -C "$APPREPO" commit -qm ta; git -C "$APPREPO" checkout -q main
want="$(git -C "$APPREPO" remote get-url origin | sed -e 's/\.git$//' -e 's#.*[:/]\([^/]*/[^/]*\)$#\1#')"
mkdir -p "$REPO/config"
printf -- '- id: toy\n  name: Toy\n  repo: apps/toy-factory\n  posture: direct-PR\n  git: { host: local, owner: %s, repo: %s, remote: origin, default_branch: main, auth: gh }\n  home: toy\n  kind: electron\n  contract: 1\n' "${want%/*}" "${want#*/}" >"$REPO/config/app-repos.yaml"
: >"$TMP/enrol.log"; : >"$TMP/enrol-fleet.log"
out="$(GATHER_REPO="$APPREPO" GATHER_HOUSE= GATHER_FLEET= YMIR_CANDIDATE_ME=scratch YMIR_APP_REGISTRY="$REPO/config/app-repos.yaml" bash "$G" ta --candidate --plan 434 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "an app candidate cuts and pushes without a PR" || bad "app candidate rc=$rc: $out"
grep -q 'enrol yggdrasil/gather-.* --head .* --from scratch --app toy --plan 434' "$TMP/enrol.log" 2>/dev/null && ok "the app candidate marker names the app" || bad "no app enrol: $(cat "$TMP/enrol.log" 2>/dev/null) $out"
grep -q 'enrol-fleet yggdrasil/gather-.* --head .* --app toy --plan 434' "$TMP/enrol-fleet.log" 2>/dev/null && ok "the fleet is marked for the app candidate" || bad "no app enrol-fleet: $(cat "$TMP/enrol-fleet.log" 2>/dev/null) $out"

exit "$fail"
