#!/usr/bin/env bash
# test_local_ci.sh — bin/forge/local-ci.sh judges each open PR head once and posts a `local-ci` commit status.
#
#   a green head          → pending, then success; the commands ran in a checkout of THAT head
#   a second pass         → posts nothing (one verdict per sha, read back from GitHub and the done marker)
#   check --force         → runs and posts again
#   a red head            → failure, and the description names the first failing command
#   a command too slow    → failure, "timed out after"
#   a pending a dead pass left behind → taken over without posting pending twice
#   a head gh calls isCrossRepository (a fork) → never run: not this repository's own code
#   a repo that is not PRIVATE, or whose visibility cannot be read → refused, no head judged
#   a pass sent TERM          → the lock goes back, the running command dies, it leaves (143); no overlap
#   no config in the home → a quiet pass that touches nothing
#   the heavy lane        → the run takes it (a held lane makes the head wait, still pending)
#
# Hermetic: gh is a stub that keeps statuses in temp files; git is real but every "remote" is a bare
# repository in the temp dir (LOCAL_CI_GIT_BASE), so nothing reaches the network. HOME, the home, the
# state, the cache and the heavy-slot lock are all fenced.
set -u
export YMIR_GOVERNOR=off   # the machine's strain is the governor's own test (bin/fleet/tests/test_room_governor.sh)
unset YMIR_HOARD_LIB_LOADED YMIR_HEAVY_SLOT_HELD YMIR_STATE_DIR YMIR_SETTINGS_DIR LOCAL_CI_CONFIG LOCAL_CI_TIMEOUT
HERE="${BASH_SOURCE[0]%/*}"
ROOT="$(realpath "$HERE/../../..")"
CI="$ROOT/bin/forge/local-ci.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -8)"; return 0; }

mkdir -p "$T/bin" "$T/home/config" "$T/user" "$T/fix" "$T/remotes/acme"
export HOME="$T/user" YMIR_HOME="$T/home" XDG_CACHE_HOME="$T/cache" XDG_STATE_HOME="$T/xstate" \
  YMIR_HEAVY_SLOT="$T/slot/heavy-slot.lock" YMIR_HEAVY_SLOTS=1 YMIR_FLEET_REGISTRY="$T/no-fleet.json" \
  LOCAL_CI_GIT_BASE="$T/remotes" LOCAL_CI_LOCK_WAIT=2 FIX="$T/fix" GHLOG="$T/gh.log" \
  GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1 PATH="$T/bin:$PATH"
git config --file "$T/gitconfig" user.name t; git config --file "$T/gitconfig" user.email t@t.invalid
git config --file "$T/gitconfig" init.defaultBranch main

# ── the stub gh: open PRs from a file, statuses kept per sha the way GitHub keeps them ─────────────
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
F="${FIX:?}"
case "$1 $2" in
  "pr list") cat "$F/prs.json" ;;
  # repo view <owner/name> --json visibility -q .visibility — one "owner/name VISIBILITY" per line
  "repo view")
    awk -v r="$3" '$1==r{print $2; f=1} END{exit !f}' "$F/visibility" 2>/dev/null ;;
  # pr view <n> -R <repo> --json isCrossRepository -q .isCrossRepository — answered from prs.json
  "pr view")
    python3 - "$F/prs.json" "$3" <<'PY'
import json, sys
rows = json.load(open(sys.argv[1])) or []
hit = [p for p in rows if str(p.get("number")) == sys.argv[2]]
print("true" if hit and hit[0].get("isCrossRepository") else "false")
PY
    ;;
  "api -X")
    # api -X POST repos/<o>/<r>/statuses/<sha> -f state=… -f context=… -f description=…
    sha="${4##*/}"; st="" ctx="" desc=""
    shift 4
    while [ $# -gt 0 ]; do case "$2" in state=*) st="${2#state=}" ;; context=*) ctx="${2#context=}" ;; description=*) desc="${2#description=}" ;; esac; shift 2; done
    printf 'POST %s %s %s\n' "$sha" "$st" "$desc" >>"$GHLOG"
    n=$(( $(cat "$F/seq" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$F/seq"
    python3 - "$F/st-$sha.json" "$st" "$ctx" "$desc" "$n" <<'PY'
import json, os, sys
p, st, ctx, desc, n = sys.argv[1:]
rows = json.load(open(p)) if os.path.exists(p) else []
rows.insert(0, {"id": int(n), "state": st, "context": ctx, "description": desc, "created_at": f"2026-12-12T00:00:{int(n):02d}Z"})
json.dump(rows, open(p, "w"))
PY
    echo '{}' ;;
  "api repos/"*)
    sha="${2#repos/*/*/commits/}"; sha="${sha%%/*}"
    [ -e "$F/st-$sha.json" ] && cat "$F/st-$sha.json" || echo '[]' ;;
  *) echo "stub gh: unhandled $*" >&2; exit 1 ;;
esac
GH
chmod +x "$T/bin/gh"

# ── a "remote": a bare repo with PR heads at refs/pull/<n>/head ─────────────────────────────────────
W="$T/src"; git init -q "$W"
cat >"$W/check.sh" <<'SH'
#!/usr/bin/env bash
cat marker.txt >>"$OUT"
[ "$(cat marker.txt)" != red ]
SH
printf 'base\n' >"$W/marker.txt"; git -C "$W" add . ; git -C "$W" commit -qm base
printf 'acme/widget PRIVATE\n' >"$FIX/visibility"
git clone -q --bare "$W" "$T/remotes/acme/widget.git"
head_for() {  # <pr> <marker> → sha; pushes the PR head to the remote
  printf '%s\n' "$2" >"$W/marker.txt"; git -C "$W" commit -q --allow-empty -am "pr $1: $2"
  git -C "$W" push -q -f "$T/remotes/acme/widget.git" "HEAD:refs/pull/$1/head"
  git -C "$W" rev-parse HEAD
}
G="$(head_for 7 green)"
R="$(head_for 8 red)"
S="$(head_for 9 slow)"

export OUT="$T/ran.txt"
cat >"$T/home/config/local-ci.yaml" <<YAML
version: 1
timeout: 30
repos:
  - repo: acme/widget
    commands:
      - "true"
      - bash check.sh
      - run: "if [ \"\$(cat marker.txt)\" = slow ]; then sleep 20; fi"
        timeout: 2
YAML
posts()  { grep -c "^POST $1 $2" "$GHLOG" 2>/dev/null || true; }

echo "local-ci: judge each open PR head once, post a local-ci commit status"

# 1 · no config → a quiet pass that touches nothing
mv "$T/home/config/local-ci.yaml" "$T/cfg.yaml"
out="$(bash "$CI" run --once 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q "no config" && [ ! -e "$GHLOG" ] && ok "no config in the home: exit 0, says so, posts nothing" || bad "no-config pass" "$out"
mv "$T/cfg.yaml" "$T/home/config/local-ci.yaml"

# 2 · a green head: pending then success, run in a checkout of that head
printf '[{"number":7,"headRefOid":"%s"}]' "$G" >"$FIX/prs.json"
out="$(bash "$CI" run --once 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(posts "$G" pending)" = 1 ] && [ "$(posts "$G" success)" = 1 ] && ok "a green head posts pending, then success" || bad "green head" "$out
$(cat "$GHLOG" 2>/dev/null)"
grep -q "^green$" "$OUT" 2>/dev/null && ok "the commands ran in a checkout of the PR's head" || bad "the commands did not see the head" "$(cat "$OUT" 2>/dev/null)"
grep -q "success.*command(s) passed" "$GHLOG" && ok "the success description counts the commands" || bad "success description" "$(cat "$GHLOG")"
[ -z "$(ls -A "$XDG_CACHE_HOME/ymir/local-ci/work" 2>/dev/null)" ] && ok "the scratch worktree is removed after the run" || bad "scratch worktree left behind" "$(ls "$XDG_CACHE_HOME/ymir/local-ci/work")"
[ -d "$XDG_CACHE_HOME/ymir/local-ci/repos/acme_widget.git" ] && ok "the bare clone is cached under XDG_CACHE_HOME" || bad "no cached bare clone"

# 3 · a second pass posts nothing: one verdict per sha
before="$(wc -l <"$GHLOG")"
out="$(bash "$CI" run --once 2>&1)"
[ "$(wc -l <"$GHLOG")" = "$before" ] && ok "a second pass posts nothing for a judged sha" || bad "posted twice" "$(cat "$GHLOG")"
rm -rf "$T/home/state/local-ci/done"
out="$(bash "$CI" run --once 2>&1)"
[ "$(wc -l <"$GHLOG")" = "$before" ] && printf '%s' "$out" | grep -q "already carries local-ci=success" && ok "with the done marker gone, GitHub's own status still stops a second post" || bad "posted again without the marker" "$out"

# 4 · check --force runs and posts again
out="$(bash "$CI" check acme/widget 7 --force 2>&1)"
[ "$(posts "$G" success)" = 2 ] && ok "check --force judges the head again" || bad "force did not re-run" "$out"
out="$(bash "$CI" check acme/widget 7 2>&1)"
[ "$(posts "$G" success)" = 2 ] && ok "check without --force leaves a judged head alone" || bad "check re-ran without force" "$out"

# 5 · a red head: failure, the description names the command
printf '[{"number":8,"headRefOid":"%s"}]' "$R" >"$FIX/prs.json"
out="$(bash "$CI" run --once 2>&1)"
[ "$(posts "$R" failure)" = 1 ] && grep -q "^POST $R failure failed (exit 1): bash check.sh" "$GHLOG" && ok "a failing command posts failure and names itself" || bad "red head" "$out
$(cat "$GHLOG")"

# 6 · a timeout is a failure
printf '[{"number":9,"headRefOid":"%s"}]' "$S" >"$FIX/prs.json"
t0=$(date +%s); out="$(bash "$CI" run --once 2>&1)"; took=$(( $(date +%s) - t0 ))
grep -q "^POST $S failure timed out after 2s" "$GHLOG" && ok "a command past its timeout posts failure, timed out" || bad "timeout" "$out
$(cat "$GHLOG")"
[ "$took" -lt 18 ] && ok "the timeout cut the command short (${took}s)" || bad "the timeout did not cut the command (${took}s)"

# 7 · a pending a dead pass left behind is taken over, not posted twice
P="$(head_for 10 green)"
printf '[{"number":10,"headRefOid":"%s"}]' "$P" >"$FIX/prs.json"
gh api -X POST "repos/acme/widget/statuses/$P" -f state=pending -f context=local-ci -f "description=running" >/dev/null
out="$(bash "$CI" run --once 2>&1)"
[ "$(posts "$P" pending)" = 1 ] && [ "$(posts "$P" success)" = 1 ] && ok "a stale pending is taken over: one pending, one success" || bad "stale pending" "$out
$(grep "$P" "$GHLOG")"

# 8 · another context's status does not count as ours
Q="$(head_for 11 green)"
printf '[{"number":11,"headRefOid":"%s"}]' "$Q" >"$FIX/prs.json"
gh api -X POST "repos/acme/widget/statuses/$Q" -f state=success -f context=other-ci -f "description=x" >/dev/null
out="$(bash "$CI" run --once 2>&1)"
[ "$(posts "$Q" success)" = 2 ] && ok "another context's status is not a local-ci verdict" || bad "other context" "$out"

# 9 · the heavy lane: a held lane makes the head wait, left pending; a free one lets it run
H="$(head_for 12 green)"
printf '[{"number":12,"headRefOid":"%s"}]' "$H" >"$FIX/prs.json"
mkdir -p "$T/slot"
( bash "$ROOT/bin/heavy-slot.sh" run --name "a build" -- sleep 8 ) >/dev/null 2>&1 & holder=$!
for _ in $(seq 1 50); do bash "$ROOT/bin/heavy-slot.sh" status >/dev/null 2>&1; [ $? = 3 ] && break; sleep 0.1; done
out="$(LOCAL_CI_SLOT_WAIT=1 bash "$CI" run --once 2>&1)"
[ "$(posts "$H" pending)" = 1 ] && [ "$(posts "$H" success)" = 0 ] && printf '%s' "$out" | grep -q "heavy lane" && ok "a held heavy lane leaves the head pending, and says so" || bad "slot held" "$out"
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
out="$(bash "$CI" run --once 2>&1)"
[ "$(posts "$H" pending)" = 1 ] && [ "$(posts "$H" success)" = 1 ] && ok "once the lane is free the next pass finishes it, without a second pending" || bad "after the slot" "$out"

# 10 · a fork's head is never run: another repository's code does not run on this host
N="$(head_for 13 green)"
printf '[{"number":13,"headRefOid":"%s","isCrossRepository":true}]' "$N" >"$FIX/prs.json"
before="$(wc -l <"$GHLOG")"
out="$(bash "$CI" run --once 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q "fork's head" && [ "$(wc -l <"$GHLOG")" = "$before" ] \
  && ok "a fork head is skipped, and posts nothing" || bad "fork head was not skipped" "$out
$(cat "$GHLOG" 2>/dev/null)"
[ "$(posts "$N" pending)" = 0 ] && ok "a fork head never even gets a pending status" || bad "a fork head was posted to"
ran_before="$(wc -l <"$OUT" 2>/dev/null || echo 0)"
out="$(bash "$CI" _job acme/widget 13 "$N" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(posts "$N" pending)" = 0 ] && [ "$(wc -l <"$OUT" 2>/dev/null || echo 0)" = "$ran_before" ] \
  && printf '%s' "$out" | grep -q "fork's head" \
  && ok "_job itself refuses a fork head: no fetch, no command, nothing posted" || bad "_job ran a fork head (rc $rc)" "$out"

# 11 · a repository that is not PRIVATE is refused: none of its heads is run
W2="$(head_for 14 green)"
printf '[{"number":14,"headRefOid":"%s","isCrossRepository":false}]' "$W2" >"$FIX/prs.json"
printf 'acme/widget PUBLIC\n' >"$FIX/visibility"
out="$(bash "$CI" run --once 2>&1)"
[ "$(posts "$W2" pending)" = 0 ] && [ "$(posts "$W2" success)" = 0 ] && printf '%s' "$out" | grep -q "PUBLIC — not PRIVATE" \
  && ok "a PUBLIC repo is refused, and says why" || bad "a public repo was judged" "$out
$(cat "$GHLOG" 2>/dev/null)"
out="$(bash "$CI" check acme/widget 14 --force 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(posts "$W2" success)" = 0 ] && ok "check refuses a public repo too, --force included" || bad "check ran a public head (rc $rc)" "$out"
: >"$FIX/visibility"
out="$(bash "$CI" check acme/widget 14 --force 2>&1)"; rc=$?
[ "$rc" = 1 ] && [ "$(posts "$W2" success)" = 0 ] && printf '%s' "$out" | grep -q "cannot be read" \
  && ok "an unreadable visibility is refused, never assumed private" || bad "unreadable visibility (rc $rc)" "$out"
printf 'acme/widget PRIVATE\n' >"$FIX/visibility"

# 12 · a stopping signal gives the lock back and takes the pass down with it
K="$(head_for 15 green)"
printf '[{"number":15,"headRefOid":"%s"}]' "$K" >"$FIX/prs.json"
cp "$T/home/config/local-ci.yaml" "$T/cfg-keep.yaml"
cat >"$T/home/config/local-ci.yaml" <<YAML
version: 1
repos:
  - repo: acme/widget
    commands:
      - run: "echo \$\$ >'$T/cmd.pid'; exec sleep 60"
        timeout: 120
YAML
rm -f "$T/cmd.pid"
lock="$T/home/state/local-ci/pass.lock"
rm -rf "$lock"
bash "$CI" run --once >"$T/sig.out" 2>&1 & passpid=$!
for _ in $(seq 1 100); do [ -f "$lock/pid" ] && break; sleep 0.1; done
[ -f "$lock/pid" ] && ok "a running pass holds the lock" || bad "the pass took no lock" "$(cat "$T/sig.out" 2>/dev/null)"
sleep 1
kill -TERM "$passpid" 2>/dev/null
( sleep 25; kill -9 "$passpid" 2>/dev/null ) & guard=$!   # kill: guard after a stopped test pass
wait "$passpid" 2>/dev/null; rcsig=$?
kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null
[ "$rcsig" = 143 ] && ok "a TERM ends the pass with its signal's exit code (143)" || bad "exit $rcsig after TERM" "$(cat "$T/sig.out" 2>/dev/null)"
[ ! -e "$lock" ] && ok "a TERM gives the lock back" || bad "the lock was left behind by a stopped pass"
cmdpid="$(cat "$T/cmd.pid" 2>/dev/null)"
for _ in $(seq 1 30); do [ -n "$cmdpid" ] && kill -0 "$cmdpid" 2>/dev/null || break; sleep 0.1; done
if [ -z "$cmdpid" ]; then bad "the configured command never started, so the TERM test proved nothing" "$(cat "$T/sig.out" 2>/dev/null)"
elif kill -0 "$cmdpid" 2>/dev/null; then bad "a TERM left the configured command running (pid $cmdpid) beside the next pass"; kill -9 "$cmdpid" 2>/dev/null   # kill: test fixture command
else ok "a TERM takes the running command down too, through heavy-slot, _job, the subshell and timeout"; fi
cp "$T/cfg-keep.yaml" "$T/home/config/local-ci.yaml"
out="$(bash "$CI" run --once 2>&1)"
printf '%s' "$out" | grep -q "another pass holds" && bad "a stopped pass left the lock: the next pass stood down" "$out" \
  || ok "the next pass takes the lock at once, so passes cannot overlap"

# 13 · status and usage
out="$(bash "$CI" status 2>&1)"
printf '%s' "$out" | grep -q "acme/widget" && printf '%s' "$out" | grep -q "failure" && ok "status shows the config and the ledger" || bad "status" "$out"
bash "$CI" bogus >/dev/null 2>&1; [ $? = 2 ] && ok "an unknown verb is a usage error (2)" || bad "usage exit"
bash "$CI" check acme/unknown 1 >/dev/null 2>&1; [ $? = 1 ] && ok "check of a repo not in the config refuses" || bad "unknown repo"

# 14 · a repo that names a machine runs there only; off the heart a scheduled pass leaves unnamed repos alone
printf 'version: 1\nrepos:\n  - repo: acme/here\n    host: me\n    commands: [true]\n  - repo: acme/there\n    host: other\n    commands: [true]\n  - repo: acme/anywhere\n    commands: [true]\n' >"$T/hosts.yaml"
rows() { LOCAL_CI_CONFIG="$T/hosts.yaml" LOCAL_CI_HOST=me bash "$CI" status 2>&1 | grep '^  acme/[a-z]*  \[' | grep -o 'acme/[a-z]*' | tr '\n' ' '; }
out="$(rows)"; [ "$out" = "acme/here acme/anywhere " ] && ok "a repo naming another machine is left to it" || bad "host filter" "$out"
printf '{"heart":"elsewhere","hosts":{"elsewhere":{"roles":["heart"]}}}\n' >"$T/fleet.json"
out="$(LOCAL_CI_SCHEDULED=1 YMIR_FLEET_REGISTRY="$T/fleet.json" rows)"; [ "$out" = "acme/here " ] && ok "off the heart a scheduled pass judges only what names this machine" || bad "scheduled off the heart" "$out"

printf 'local-ci: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
