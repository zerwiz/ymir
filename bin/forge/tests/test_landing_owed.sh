#!/usr/bin/env bash
# test_landing_owed.sh — plan 410 Part A: a receipt is not landed, a refused push says so first, and the daily
# landing clock wakes once. Every road runs against a temporary state dir and a stubbed gh; nothing real is touched.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
LAND="$ROOT/bin/forge/landing_owed.py"
VEIL="$ROOT/bin/agents/veil.sh"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home"; mkdir -p "$HOME"
S="$WORK/state"; mkdir -p "$S/eindri-reports"
export YMIR_STATE_DIR="$S" BROKK_HELM_STATE="$S"
unset BROKK_STATE_OVERRIDE BROKK_MACHINE_STATE_DIR
fail=0; n=0
ok() { n=$((n + 1)); printf 'PASS: %s\n' "$1"; }
bad() { n=$((n + 1)); fail=1; printf 'FAIL: %s\n' "$1"; }

# a stub gh: `pr list --head <b>` answers from $GH_PRS (lines "<branch> <state> <url>"), `pr view <url>` from the same
BIN="$WORK/bin"; mkdir -p "$BIN"
cat >"$BIN/gh" <<'STUB'
#!/usr/bin/env bash
[ "${GH_DOWN:-0}" = 1 ] && exit 1
case "$1 $2" in
  "pr list") b=""; while [ $# -gt 0 ]; do [ "$1" = --head ] && b="$2"; shift; done
             printf '['; sep=""; while read -r br st url; do [ "$br" = "$b" ] || continue
               printf '%s{"state":"%s","url":"%s"}' "$sep" "$st" "$url"; sep=","; done <<<"${GH_PRS:-}"; printf ']\n' ;;
  "pr view") while read -r br st url; do [ "$url" = "$3" ] && { echo "$st"; exit 0; }; done <<<"${GH_PRS:-}"; exit 1 ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$BIN/gh"
export LANDING_GH="$BIN/gh" LANDING_BOUND=10

# a repo with an origin on GitHub's shape (only the URL is read), and an errand branch with one unpushed commit
R="$WORK/repo"; git init -q -b main "$R"; git -C "$R" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
git -C "$R" remote add origin https://github.com/owner/repo.git
git -C "$R" switch -q -c eindri/alpha; git -C "$R" -c user.email=t@t -c user.name=t commit -q --allow-empty -m work
TIP="$(git -C "$R" rev-parse HEAD)"
report() {  # <errand> <where> [status-line]
  printf '2026-12-11 10:00 EET — done: built it\n\n## Record\n\ncommit: %s work\nbranch: eindri/%s\nrepo: %s\nmachine: %s\nwhere: %s\n' \
    "${TIP:0:9}" "$1" "$R" "$(hostname -s 2>/dev/null || uname -n)" "$2" >"$S/eindri-reports/$1.md"
  printf '%s\n' "${3:-done: built it}" >"$S/$1.status"
}

# ── 1. owed: the reading of a report ──────────────────────────────────────────────────────────────────────────
report alpha "local only"
out="$(python3 "$LAND" owed alpha --no-check)"; rc=$?
[ "$rc" = 3 ] && printf '%s' "$out" | grep -q '"why": "unpushed' && ok "local-only commits are owed" || bad "local-only owed (rc $rc: $out)"
GH_PRS="eindri/alpha OPEN https://github.com/owner/repo/pull/7" python3 "$LAND" owed alpha >/dev/null; rc=$?
[ "$rc" = 0 ] && ok "an OPEN pull request for the branch lands it" || bad "open PR lands (rc $rc)"
GH_PRS="eindri/alpha CLOSED https://github.com/owner/repo/pull/7" python3 "$LAND" owed alpha >/dev/null; rc=$?
[ "$rc" = 3 ] && ok "a closed, unmerged PR lands nothing" || bad "closed PR still owed (rc $rc)"
report beta pushed "done: shipped in PR https://github.com/owner/repo/pull/9 (batch b)"
GH_PRS="x MERGED https://github.com/owner/repo/pull/9" python3 "$LAND" owed beta >/dev/null; rc=$?
[ "$rc" = 0 ] && ok "a gather's 'shipped in PR' status line lands the errand" || bad "status PR lands (rc $rc)"
GH_DOWN=1 python3 "$LAND" owed beta >/dev/null; rc=$?
[ "$rc" = 3 ] && ok "a PR GitHub could not read is not called landed" || bad "unread PR not landed (rc $rc)"
printf '2026-12-11 — done: a report, no commit\n\n## Record\n\ncommit: none — nothing committed\n' >"$S/eindri-reports/gamma.md"
python3 "$LAND" owed gamma --no-check >/dev/null; rc=$?
[ "$rc" = 0 ] && ok "a report with nothing committed owes nothing" || bad "nothing committed (rc $rc)"

printf '2026-12-11 — done: a report\n\n## Record\n\ncommit: nothing committed (%s is the base)\nwhere: local only\n' "${TIP:0:9}" >"$S/eindri-reports/delta.md"
python3 "$LAND" owed delta --no-check >/dev/null; rc=$?
[ "$rc" = 0 ] && ok "the core's own words 'nothing committed' owe nothing" || bad "'nothing committed' (rc $rc)"
# pushed straight to origin's default branch: landed once origin holds the commit, owed while it does not
M="$WORK/direct"; git init -q -b main "$M"; git -C "$M" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
git -C "$M" update-ref refs/remotes/origin/main HEAD; git -C "$M" -c user.email=t@t -c user.name=t commit -q --allow-empty -m direct
printf '## Record\n\ncommit: %s direct\nbranch: main\nrepo: %s\nwhere: pushed\n' "$(git -C "$M" rev-parse --short HEAD)" "$M" >"$S/eindri-reports/epsilon.md"
python3 "$LAND" owed epsilon --no-check >/dev/null; rc=$?
[ "$rc" = 3 ] && ok "a commit origin/main does not hold is still owed" || bad "unheld main commit (rc $rc)"
git -C "$M" update-ref refs/remotes/origin/main HEAD
python3 "$LAND" owed epsilon --no-check >/dev/null; rc=$?
[ "$rc" = 0 ] && ok "a commit on origin's default branch is landed, no PR asked" || bad "direct push landed (rc $rc)"

# ── 2. the Veil: a receipt is not landed ──────────────────────────────────────────────────────────────────────
export VEIL_STATE="$S/veil" VEIL_TELL_DOOR=/bin/true VEIL_PANE_DOOR=/bin/true VEIL_REPLY_DOOR=/bin/true
id="$(bash "$VEIL" send --queued --from "agent alpha" "DONE: built it" | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
ans="$(GH_PRS="" bash "$VEIL" received "$id" --by helm 2>&1)"
printf '%s' "$ans" | grep -q 'OWED: PUSH — alpha (eindri/alpha)' && ok "the receipt says OWED: PUSH with the branch" || bad "receipt names the duty: $ans"
printf '%s' "$ans" | grep -q 'bin/forge/gather.sh alpha' && ok "the receipt names the command that lands it" || bad "receipt names the command"
bash "$VEIL" status "$id" | grep -q '"OWED: PUSH"' && ok "the item's stage is OWED: PUSH, not RECEIVED" || bad "stage OWED: $(bash "$VEIL" status "$id")"
bash "$VEIL" owed >/dev/null; rc=$?
[ "$rc" = 3 ] && ok "owed lists it (exit 3)" || bad "owed exit $rc"
bash "$VEIL" owed --json | grep -q '"errand": "alpha"' && ok "owed --json carries the errand" || bad "owed json"
GH_PRS="eindri/alpha OPEN https://github.com/owner/repo/pull/7" bash "$VEIL" owed --read-only >/dev/null; rc=$?
[ "$rc" = 0 ] && bash "$VEIL" status "$id" | grep -q '"OWED: PUSH"' && ok "--read-only sees it landed and writes nothing" || bad "read-only (rc $rc)"
GH_PRS="eindri/alpha OPEN https://github.com/owner/repo/pull/7" bash "$VEIL" owed --check >/dev/null; rc=$?
[ "$rc" = 0 ] && bash "$VEIL" status "$id" | grep -q '"RECEIVED"' && ok "--check closes it once a PR exists" || bad "check closes (rc $rc)"
id2="$(bash "$VEIL" send --queued --from "agent beta" "DONE" | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
GH_PRS="x MERGED https://github.com/owner/repo/pull/9" bash "$VEIL" received "$id2" 2>&1 | grep -q OWED && bad "a landed errand is not owed" || ok "a receipt of landed work owes nothing"
id3="$(bash "$VEIL" send --queued --from "script x" "a note" | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
bash "$VEIL" received "$id3" 2>&1 | grep -q OWED && bad "a script's note is never owed" || ok "only an agent's report carries the duty"
id4="$(bash "$VEIL" send --queued --from "agent alpha" "DONE again" | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
bash "$VEIL" received "$id4" >/dev/null 2>&1
bash "$VEIL" landed "$id4" https://github.com/owner/repo/pull/8 >/dev/null 2>&1; rc=$?
[ "$rc" = 1 ] && ok "landed refuses a PR GitHub does not show OPEN or MERGED" || bad "landed refuses (rc $rc)"
GH_PRS="x OPEN https://github.com/owner/repo/pull/8" bash "$VEIL" landed "$id4" https://github.com/owner/repo/pull/8 >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok "landed closes an item by hand with a real PR" || bad "landed by hand (rc $rc)"

# ── 3. the digest: owed pushes first ──────────────────────────────────────────────────────────────────────────
id5="$(bash "$VEIL" send --queued --from "agent alpha" "DONE third" | sed -n '2s/^  "\([^"]*\)".*/\1/p')"
bash "$VEIL" received "$id5" >/dev/null 2>&1
B="$WORK/bare.git"; git init -q --bare "$B"; C="$WORK/clone"; git clone -q "$B" "$C" 2>/dev/null
git -C "$C" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base; git -C "$C" push -q origin HEAD:main 2>/dev/null
git -C "$C" fetch -q origin
dig="$(SAGA_LAND_REPO="$C" SAGA_LAND_GH=/nonexistent bash "$ROOT/bin/time/saga-land-warnings.sh")"
first="$(printf '%s\n' "$dig" | sed -n 2p)"
case "$first" in '  "owed","alpha (eindri/alpha)'*) ok "the landing section shows the owed push first" ;; *) bad "owed first: $dig" ;; esac

# ── 4. a refused push: first line, a record, one wake ─────────────────────────────────────────────────────────
: >"$S/.wake-queue"
F="$WORK/fixture"; mkdir -p "$F/.githooks" "$F/bin/gates/guards" "$F/bin/forge"
cp "$ROOT/.githooks/pre-push" "$F/.githooks/"; cp "$LAND" "$F/bin/forge/"; : >"$F/bin/gates/guards.sh"
printf '#!/usr/bin/env bash\nexit 1\n' >"$F/bin/gates/guards/branch-guard.sh"
git -C "$F" init -q -b eindri/delta; git -C "$F" -c user.email=t@t -c user.name=t commit -q --allow-empty -m d
DT="$(git -C "$F" rev-parse HEAD)"
line="refs/heads/eindri/delta $DT refs/heads/eindri/delta 0000000000000000000000000000000000000000"
hook="$(cd "$F" && printf '%s\n' "$line" | bash .githooks/pre-push 2>&1 >/dev/null)"; rc=$?
[ "$rc" = 1 ] && ok "the hook still refuses" || bad "hook rc $rc"
case "$(printf '%s\n' "$hook" | head -1)" in "PUSH REFUSED: eindri/delta"*) ok "the refusal's first line is PUSH REFUSED and the branch" ;; *) bad "first line: $hook" ;; esac
[ "$(grep -c 'PUSH REFUSED: eindri/delta' "$S/.wake-queue")" = 1 ] && ok "the arm is woken once, naming the branch" || bad "wake: $(cat "$S/.wake-queue")"
(cd "$F" && printf '%s\n' "$line" | bash .githooks/pre-push >/dev/null 2>&1)
[ "$(grep -c 'PUSH REFUSED: eindri/delta' "$S/.wake-queue")" = 1 ] && ok "the same branch at the same tip does not wake twice" || bad "second wake"
[ -s "$S/landing/refused/delta.json" ] && ok "the refusal is recorded for the errand" || bad "refused record"
(cd "$F" && printf '%s\n' "$line" | YMIR_PUSH_REFUSED_WAKE=off bash .githooks/pre-push 2>&1 >/dev/null | head -1 | grep -q '^PUSH REFUSED: eindri/delta') \
  && ok "with the wake off the first line still says it" || bad "wake off first line"
fl="$(python3 "$LAND" first-line delta)"; rc=$?
[ "$rc" = 0 ] && case "$fl" in "PUSH REFUSED: eindri/delta"*) true ;; *) false ;; esac && ok "first-line gives the report's opening line" || bad "first-line: $fl"
git -C "$F" update-ref refs/remotes/origin/eindri/delta "$DT"
python3 "$LAND" first-line delta >/dev/null; rc=$?
[ "$rc" = 1 ] && ok "once the branch is on the remote, the refusal is history" || bad "first-line after push (rc $rc)"

# ── 5. the daily landing clock ────────────────────────────────────────────────────────────────────────────────
: >"$S/.wake-queue"; rm -rf "$S/veil"
report omega "local only"
touch -d '30 hours ago' "$S/eindri-reports/omega.md"
touch -d '2 hours ago' "$S/eindri-reports/alpha.md"
python3 "$LAND" clock --dry-run | grep -q '"omega"' && ok "the clock names an errand finished 30 h ago with no PR" || bad "clock names omega"
[ -s "$S/.wake-queue" ] && bad "a dry run wakes nobody" || ok "a dry run wakes nobody"
out="$(python3 "$LAND" clock)"; rc=$?
[ "$rc" = 0 ] && ok "owed work is a state: the clock that raises a wake exits 0" || bad "clock rc=$rc on owed work"
printf '%s' "$out" | grep -q '"alpha"' && bad "an errand younger than 24 h is not named" || ok "an errand younger than 24 h is not named"
[ "$(grep -c '^.*LANDING: ' "$S/.wake-queue")" = 1 ] && grep -q 'omega (eindri/omega' "$S/.wake-queue" \
  && grep -q 'bin/forge/gather.sh omega' "$S/.wake-queue" && ok "one wake names the errand, its branch and the command" || bad "clock wake: $(cat "$S/.wake-queue")"
python3 "$LAND" clock >/dev/null; rc=$?
[ "$rc" = 0 ] && [ "$(grep -c 'LANDING: ' "$S/.wake-queue")" = 1 ] && ok "a second run does not ring again (plan 404)" || bad "clock rang twice (rc $rc)"
printf '## Record\n\ncommit: %s work\nbranch: eindri/omega\nrepo: %s\nwhere: local only\n' "${TIP:0:9}" "$R" >"$S/eindri-reports/omega-again.md"
printf 'done: built it\n' >"$S/omega-again.status"; touch -d '30 hours ago' "$S/eindri-reports/omega-again.md"
python3 "$LAND" clock >/dev/null
[ "$(grep -c 'LANDING: ' "$S/.wake-queue")" = 1 ] && ok "a second errand on a named branch does not ring that branch again" || bad "branch rang twice: $(cat "$S/.wake-queue")"
report sigma pushed; touch -d '30 hours ago' "$S/eindri-reports/sigma.md"
GH_DOWN=1 python3 "$LAND" clock 2>/dev/null | grep -q sigma && bad "an unread PR state is never named" || ok "an unread PR state is asked again, never named"
bash "$ROOT/bin/time/saga-land-warnings.sh" --clock --dry-run | grep -q '^landing-clock\[' && ok "the clock runs from the landing check (--clock)" || bad "--clock door"

# ── 6. a 25 h branch with no Record block (queue row 1.12): the worker never ran the terminal act ──────────────
: >"$S/.wake-queue"; rm -rf "$S/landing/clock" "$S/eindri-reports"/*.md "$S"/*.status; mkdir -p "$S/eindri-reports"
N="$WORK/norec"; git init -q -b main "$N"; g() { git -C "$N" -c user.email=t@t -c user.name=t "$@"; }
g commit -q --allow-empty -m base; g remote add origin https://github.com/owner/repo.git
g update-ref refs/remotes/origin/main HEAD
work_on() { g switch -q -c "eindri/$1" main; echo "$1" >"$N/$1"; g add "$1"; g commit -q -m "$1"; g switch -q main; }
errand() {  # <errand> <status-line> <report: yes|no> [kind]
  printf 'project=%s\nworktree=%s/.yggdrasil/%s\nkind=%s\n' "$N" "$N" "$1" "${4:-ship}" >"$S/$1.meta"
  printf '%s\n' "$2" >"$S/$1.status"; touch -d '25 hours ago' "$S/$1.status"
  [ "$3" = no ] || { printf '# %s\n\n- commits ahead of origin/main: 1\n' "$1" >"$S/eindri-reports/$1.md"
                     touch -d '25 hours ago' "$S/eindri-reports/$1.md"; }
}
work_on epsilon; errand epsilon "done: finished with 1 commit(s) and no terminal word" yes
python3 "$LAND" clock >/dev/null 2>&1; python3 "$LAND" clock >/dev/null 2>&1
[ "$(grep -c 'LANDING: ' "$S/.wake-queue")" = 1 ] && grep -q 'epsilon (eindri/epsilon, unpushed' "$S/.wake-queue" \
  && ok "a 25 h branch with no PR raises exactly one wake" || bad "25 h branch wake: $(cat "$S/.wake-queue")"
work_on zeta; errand zeta "failed: [liveness] the pane held no agent" yes
work_on eta; errand eta "done: stopped (engine stop)" no
errand theta "done: nothing to commit" yes                         # no branch of its own
work_on iota; errand iota "done: judged" yes scout
work_on kappa; errand kappa "done: built" yes
# a judge's Record names the head it judged (#1084), and a hand-written record quotes its branch
printf '\n## Record\n\ncommit: abc123def judged\nbranch: detached\nrepo: %s\nwhere: local only\n' "$N" >>"$S/eindri-reports/iota.md"
work_on lambda; errand lambda "done: built" yes
printf '\n## Record\n\n- commit: `abc123def built`\n- branch: `eindri/lambda` (worktree gone)\n- where: **local only**\n' >>"$S/eindri-reports/lambda.md"
touch -d '25 hours ago' "$S/eindri-reports/iota.md" "$S/eindri-reports/lambda.md"
out="$(GH_PRS="eindri/kappa MERGED https://github.com/owner/repo/pull/11" python3 "$LAND" clock --dry-run 2>/dev/null)"
printf '%s' "$out" | grep -q '"zeta"' && ok "a failed errand's commits are still stranded work" || bad "failed: $out"
printf '%s' "$out" | grep -q '"eta"' && ok "an errand with no report at all is still named" || bad "no report: $out"
printf '%s' "$out" | grep -Eq '"(theta|iota|kappa)"' && bad "no commits, a scout or a merged PR is not owed: $out" \
  || ok "no commits, a scout and a merged PR are not owed"

printf '%s' "$out" | grep -q '"lambda","eindri/lambda"' && ok "a quoted branch is named plainly" || bad "quoted branch: $out"

GH_DOWN=1 python3 "$LAND" clock --dry-run 2>/dev/null | grep -q '"eta"' && bad "a git-read branch rings on a PR question nobody answered" \
  || ok "a git-read branch is not named while GitHub is silent"

# landed errands must not eat the GitHub budget and starve a newer stranded one
rm -rf "$S/landing/clock" "$S/eindri-reports"/*.md "$S"/*.status; : >"$S/.wake-queue"
errand kappa "done: built" yes; touch -d '40 hours ago' "$S/eindri-reports/kappa.md"
errand epsilon "done: built" yes
export GH_PRS="eindri/kappa MERGED https://github.com/owner/repo/pull/11"
python3 "$LAND" clock --max 1 >/dev/null 2>&1; python3 "$LAND" clock --max 1 >/dev/null 2>&1
unset GH_PRS
grep -q 'epsilon (eindri/epsilon' "$S/.wake-queue" && ok "a landed errand is asked once, so the budget reaches the next" \
  || bad "starved: $(cat "$S/.wake-queue")"

# a record naming a removed worktree, or no repo at all: GitHub is asked through the errand's project
errand mu "done: built" yes; errand nu "done: built" yes
printf '\n## Record\n\ncommit: abc123def built\nbranch: eindri/mu\nrepo: %s/gone\nwhere: local only\n' "$WORK" >>"$S/eindri-reports/mu.md"
printf '\n## Record\n\ncommit: abc123def built\nbranch: eindri/nu\nwhere: **local only**\n' >>"$S/eindri-reports/nu.md"
touch -d '25 hours ago' "$S/eindri-reports/mu.md" "$S/eindri-reports/nu.md"
out="$(GH_PRS="eindri/mu MERGED https://github.com/owner/repo/pull/12" python3 "$LAND" clock --dry-run 2>/dev/null)"
printf '%s' "$out" | grep -q '"mu"' && bad "a merged PR behind a removed worktree rings: $out" || ok "a removed worktree does not hide the merged PR"
printf '%s' "$out" | grep -q '"nu","eindri/nu"' && ok "a record with no repo line is still named" || bad "no repo line: $out"

# a clone whose origin is another forge names its repository too
F="$WORK/forge-clone"; git init -q "$F"; git -C "$F" remote add origin git@forge.example.invalid:acme/widget.git
got="$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import landing_owed; print(landing_owed.slug_of(sys.argv[2]))' "$ROOT/bin/forge" "$F")"
[ "$got" = acme/widget ] && ok "a remote on another forge names its repository" || bad "forge remote: '$got'"

printf '%s tests, %s\n' "$n""$([ "$fail" = 0 ] && echo 'all passed' || echo 'FAILURES above')"
exit "$fail"
