#!/usr/bin/env bash
# Tests for bin/forge/batch-delivery.sh (plan 391): the merge, gate and decision logic, headless.
# The REAL gather.sh merges a scratch repository; the other machines are a stand-in ssh (YMIR_ROAD_SSH), each with
# its own HOME; the apps are shell one-liners; gh, the PR step and the agent are stand-ins. Nothing leaves this box.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1" >&2; fail=1; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3: $1" ;; esac; }

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
STATE="$TMP/state"
mkdir -p "$STATE" "$TMP/home/config" "$TMP/shim" "$TMP/m"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

cat >"$TMP/policy.py" <<'P'
import sys
verb = sys.argv[1] if len(sys.argv) > 1 else ""
if verb in ("name", "heart"): print("scratch")
elif verb == "get": print(sys.argv[sys.argv.index("--default") + 1] if "--default" in sys.argv else "")
P
printf '#!/usr/bin/env bash\n[ "$1 $2" = "api user" ] && { echo scratch-login; exit 0; }\nexit 1\n' >"$TMP/shim/gh"
# The road: "ssh <options> <target> <command>". The target's host picks a HOME; `gone` does not answer.
cat >"$TMP/shim/ssh" <<P
#!/usr/bin/env bash
while [ "\$1" = -o ]; do shift 2; done
host="\${1#*@}"; shift
[ "\$host" = gone ] && exit 255
mkdir -p "$TMP/m/\$host"
HOME="$TMP/m/\$host" XDG_STATE_HOME= exec bash -c "\$*"
P
chmod +x "$TMP/shim/gh" "$TMP/shim/ssh"
export WARDEN_POLICY="$TMP/policy.py" PATH="$TMP/shim:$PATH"
# Every machine has its own desk door: whatever its ~/held says holds the microphone.
for m in here two three four; do
  mkdir -p "$TMP/m/$m/ymir-runtime/bin/desk"
  printf '#!/usr/bin/env bash\ncat "$HOME/held" 2>/dev/null\nexit 0\n' >"$TMP/m/$m/ymir-runtime/bin/desk/in-call.sh"
done
export HOME="$TMP/m/here"

export YMIR_HOME="$TMP/home" YMIR_BATCH_STATE="$STATE" YMIR_HOST=here YMIR_ROAD_SSH="$TMP/shim/ssh" \
       YMIR_TAILSCALE_DIR="$TMP/ts" GATHER_SKIP_WELL=1 YMIR_BATCH_AGENT="$TMP/agent.sh"
printf '#!/usr/bin/env bash\necho "$*" >>%s/agent.log\n' "$TMP" >"$TMP/agent.sh"; chmod +x "$TMP/agent.sh"

# gather.sh is real for the merge and the gate; only the push-and-PR step (a --continue without --no-pr) is stood in
cat >"$TMP/gather.sh" <<P
#!/usr/bin/env bash
case " \$* " in
  *" --list-finished "*|*" --no-pr "*) exec bash "$ROOT/bin/forge/gather.sh" "\$@" ;;
esac
[ "\$(git -C "\$(grep '^worktree=' "$STATE/gather/\$2.manifest" | cut -d= -f2-)" rev-parse HEAD)" = "\$GATHER_EXPECT_HEAD" ] || exit 5
echo "pr \$2" >>"$TMP/events"
echo "pr=https://example.invalid/pull/1" >>"$STATE/gather/\$2.manifest"
for f in $STATE/*.status; do echo "done: shipped in PR x" >>"\$f"; done
P
export YMIR_BATCH_GATHER="$TMP/gather.sh"

# The repository has no forge scripts of its own: gather falls back to the house's (another repository's shape).
# Each case gets a fresh repository, origin and state.
n=0
fresh() {
  n=$((n + 1)); REPO="$TMP/repo$n"; ORIGIN="$TMP/origin$n.git"
  rm -rf "$STATE"; mkdir -p "$STATE"; : >"$TMP/events"; : >"$TMP/agent.log"
  git init -q --bare -b main "$ORIGIN"; git init -q -b main "$REPO"
  git -C "$REPO" remote add origin "$ORIGIN"
  printf '.yggdrasil/\n' >"$REPO/.gitignore"; printf 'shared\n' >"$REPO/shared.txt"
  git -C "$REPO" add .gitignore shared.txt; git -C "$REPO" commit -qm base; git -C "$REPO" push -q origin main
}
branch() {  # <errand> <file> <text>
  git -C "$REPO" checkout -q -b "eindri/$1" main; printf '%s\n' "$3" >"$REPO/$2"
  git -C "$REPO" add "$2"; git -C "$REPO" commit -qm "$1"; git -C "$REPO" checkout -q main
  printf 'done: committed on eindri/%s (not pushed): %s\n' "$1" "$1" >"$STATE/$1.status"
}
config() {  # <machines-json> <urgent-install>
  cat >"$TMP/home/config/batch-delivery.json" <<P
{"house":"h","fleet":"f","machines":$1,"urgent":{"install":$2},
 "repos":[{"name":"repo","path":"$REPO","gate":"echo gate >>$TMP/events","build":"echo build >>$TMP/events; echo built >out.txt",
  "artifacts":["out.txt"],"apps":[{"name":"app",
   "install":"test -f \"\$BATCH_SRC/out.txt\" && echo install-\$BATCH_MACHINE >>$TMP/events",
   "check":"test ! -f \"\$BATCH_SRC/break-\$BATCH_MACHINE\" || { echo token=abcdef123456; exit 1; }",
   "remove":"echo remove-\$BATCH_MACHINE >>$TMP/events",
   "activate":"echo activate-\$BATCH_MACHINE \$(ls \"\$BATCH_SRC\") >>$TMP/events"}]}]}
P
}
ALL='[{"name":"here"},{"name":"two","ssh":"u@two"},{"name":"three","ssh":"u@three"},{"name":"four","ssh":"u@four"}]'
B="$ROOT/bin/forge/batch-delivery.sh"
count() { grep -c -- "$1" "$TMP/events"; }
worktree_of() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["worktree"])' "$STATE/batch/$1.json"; }

# ── nothing ready: nothing happens ──
fresh; config "$ALL" false
out="$(bash "$B" run 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "an empty run exits 0" || bad "empty run $rc: $out"
has "$out" "no finished branch waits" "an empty run says so"

# ── green: two branches, one build, one gate, four machines, one PR ──
branch a a.txt a; branch b b.txt b
out="$(bash "$B" run --dry-run 2>&1)"; has "$out" "would gather" "--dry-run names what it would gather"
[ ! -s "$TMP/events" ] && ok "--dry-run does nothing" || bad "--dry-run acted"
out="$(bash "$B" run 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a green run exits 0" || bad "green run $rc: $out"
[ "$(count '^build')" = 1 ] && ok "one build" || bad "builds: $(count '^build')"
[ "$(count '^gate')" = 1 ] && ok "one gate run" || bad "gates: $(count '^gate')"
[ "$(count '^install-')" = 4 ] && [ "$(count '^remove-')" = 4 ] && ok "installed and removed on four machines" || bad "trial: $out"
[ "$(count '^pr ')" = 1 ] && ok "one PR" || bad "PRs: $(count '^pr ')"
case "$(tail -1 "$TMP/events")" in pr\ *) ok "the PR comes after every trial" ;; *) bad "the PR did not come last" ;; esac
[ ! -s "$TMP/agent.log" ] && ok "a clean run calls no agent" || bad "an agent was called: $(cat "$TMP/agent.log")"
[ -z "$(ls "$TMP/m/two/.local/state/ymir/batch-trial" 2>/dev/null)" ] && ok "no trial is left on a machine" || bad "a trial was left"

# ── one app red on one machine: no PR, one agent call, no secret in a log ──
fresh; config "$ALL" false; branch c break-three x; branch keep keep.txt k
out="$(bash "$B" run 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a red trial exits 1" || bad "red run $rc: $out"
has "$out" '"repo/app@three","RED","check failed"' "the red app and machine are named"
[ "$(count '^pr ')" = 0 ] && ok "no PR while one machine is red" || bad "a PR was opened past a red trial"
bash "$B" run >/dev/null 2>&1
[ "$(grep -c . "$TMP/agent.log")" = 1 ] && ok "one agent call for one failure, across two runs" || bad "agent calls: $(grep -c . "$TMP/agent.log")"
grep -rq abcdef123456 "$STATE/batch" && bad "a secret reached a log" || ok "a token in output is redacted"

# ── the run that follows the fix resumes the same batch ──
wt="$(worktree_of run-repo)"
git -C "$wt" rm -q break-three; git -C "$wt" commit -qm fix
out="$(bash "$B" run 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(count '^pr ')" = 1 ] && ok "after the fix the batch ships" || bad "after the fix $rc: $out"

# ── a machine that does not answer: a named row, no PR, no agent ──
fresh; config '[{"name":"here"},{"name":"gone","ssh":"u@gone"}]' false; branch d d.txt d
out="$(bash "$B" run 2>&1)"; rc=$?
has "$out" '"repo/app@gone","RED","unreachable"' "a silent machine is a named row"
[ "$rc" = 1 ] && [ "$(count '^pr ')" = 0 ] && [ ! -s "$TMP/agent.log" ] && ok "it holds the PR and calls no agent" || bad "unreachable: $rc $(cat "$TMP/agent.log")"

# ── no machine named: nothing installed, no PR ──
config '[]' false
out="$(bash "$B" run 2>&1)"; has "$out" "no machines" "no machine named is said"
[ "$(count '^pr ')" = 0 ] && ok "no machine, no PR" || bad "a PR with no machine"

# ── a conflict calls an agent and opens nothing ──
fresh; config "$ALL" false; branch e shared.txt one; branch f shared.txt two
out="$(bash "$B" run 2>&1)"
has "$out" '"repo","conflict"' "a conflict is named"
bash "$B" run >/dev/null 2>&1
[ "$(grep -c conflict "$TMP/agent.log")" = 1 ] && [ "$(count '^pr ')" = 0 ] && ok "one agent call, no PR" || bad "conflict: $(cat "$TMP/agent.log")"

# ── the urgent lane: only marked fixes, never a PR, installs only when told ──
fresh; config "$ALL" false; branch g g.txt g; branch h h.txt h
out="$(bash "$B" urgent 2>&1)"; has "$out" "no errand is marked" "unmarked work is not urgent"
bash "$B" mark g security >/dev/null
out="$(bash "$B" urgent 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(count '^activate-')" = 0 ] && ok "urgent install is off by default" || bad "urgent off: $rc $out"
config "$ALL" true
out="$(bash "$B" urgent 2>&1)"
[ "$(count '^activate-')" = 4 ] && ok "the fix is put on four machines" || bad "activations: $(count '^activate-'): $out"
[ "$(count 'activate-.* g\.txt')" = 4 ] && [ "$(count 'h\.txt')" = 0 ] && ok "only the marked branch is in the urgent fix" || bad "urgent batch holds the wrong branches: $(cat "$TMP/events")"
: >"$TMP/events"; bash "$B" urgent >/dev/null 2>&1
[ ! -s "$TMP/events" ] && ok "an installed fix is not installed again" || bad "urgent repeated: $(cat "$TMP/events")"
[ "$(git --git-dir="$ORIGIN" for-each-ref refs/heads | wc -l)" = 1 ] && ok "the urgent lane pushes nothing" || bad "something was pushed"

# ── a trial, an activation: no bundle and no urgent batch is left behind ──
left() { ls -d "$STATE"/batch/ship/* "$REPO"/.yggdrasil/* 2>/dev/null; git -C "$REPO" for-each-ref refs/heads/yggdrasil; }
[ -z "$(left)" ] && ok "no bundle, urgent worktree or branch is left" || bad "left behind: $(left)"

# ── a second urgent fix keeps the first on the machines, though its PR left and has not merged ──
echo 'done: shipped in PR x' >>"$STATE/g.status"   # g's PR is open, main does not hold it
: >"$TMP/events"; bash "$B" mark h data >/dev/null
out="$(bash "$B" urgent 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(count 'activate-.* g\.txt h\.txt')" = 4 ] && ok "the activated tree holds both fixes" || bad "carried fix: $rc $out $(cat "$TMP/events")"
# the first fix lands on main (squashed): it is carried no longer
git -C "$REPO" checkout -q main; git -C "$REPO" merge -q --squash eindri/g >/dev/null; git -C "$REPO" commit -qm "g squashed"; git -C "$REPO" push -q origin main
: >"$TMP/events"; bash "$B" urgent >/dev/null 2>&1
git -C "$REPO" show-ref -q refs/heads/urgent/g && bad "a landed fix is still carried" || ok "a landed fix is carried no longer"
git -C "$REPO" show-ref -q refs/heads/urgent/h && ok "the unlanded fix is still carried" || bad "urgent/h is gone"
[ ! -s "$TMP/events" ] && ok "a landing alone installs nothing" || bad "landing acted: $(cat "$TMP/events")"

# ── a call holds a desk: that machine waits, the others are fixed, no restart there, no agent ──
fresh; config "$ALL" true; branch i i.txt i; bash "$B" mark i security >/dev/null
echo Discord >"$TMP/m/two/held"
out="$(bash "$B" urgent 2>&1)"; rc=$?
has "$out" '"repo/app@two","waits","desk held"' "a held desk is a named row"
[ "$rc" = 0 ] && [ "$(count '^activate-two')" = 0 ] && [ "$(count '^activate-')" = 3 ] && [ ! -s "$TMP/agent.log" ] && ok "nothing restarts on the held desk and no agent is told" || bad "held desk: $rc $out"
[ ! -d "$STATE/batch/ship" ] || [ -z "$(ls "$STATE/batch/ship")" ] && ok "no bundle waits with the held fix" || bad "a bundle is left"
rm "$TMP/m/two/held"; : >"$TMP/events"
out="$(bash "$B" urgent 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$(count '^activate-two')" = 1 ] && [ "$(count '^activate-')" = 1 ] && [ "$(count '^install-')" = 0 ] && ok "after the call only the waiting machine is fixed, without a second trial" || bad "after the call: $rc $(cat "$TMP/events")"
[ -z "$(left)" ] && ok "the batch is closed once every machine has it" || bad "left behind: $(left)"

# ── a red urgent batch is closed when a newer fix set replaces it ──
fresh; config "$ALL" true; branch j break-two x; bash "$B" mark j security >/dev/null
bash "$B" urgent >/dev/null 2>&1; first="$(worktree_of urgent-repo)"
branch k k.txt k; bash "$B" mark k data >/dev/null; bash "$B" urgent >/dev/null 2>&1
[ ! -d "$first" ] && [ "$(ls "$REPO/.yggdrasil" | wc -l)" = 1 ] && ok "the replaced urgent batch is removed" || bad "old batch stays: $(ls "$REPO/.yggdrasil")"

# ── every secret shape is redacted, and before the cut ──
python3 - "$ROOT" <<'P' && ok "every secret shape is redacted" || bad "a secret shape passed"
import sys
sys.path.insert(0, sys.argv[1] + "/bin/forge")
from batch_delivery import redact, tail
S = "Zq9xv7Kp2mWd4Rt8"
# Every name and prefix is assembled here, so no line of this file has the shape of a credential.
J = "".join
A, P, K, T = J(("Author", "ization")), J(("PASS", "WORD")), J(("K", "EY")), J(("to", "ken"))
pem = J(("PRIVATE ", K))
rows = [f"{A}: Bearer {S}", f"{A}: Basic {S}==", f"{A.lower()}={T} {S}", f"Bearer {S}",
        f"AWS_SECRET_ACCESS_{K}={S}", f"secret_{K.lower()}: {S}", f"DB_PASS={S}", f"PG{P}='{S}'",
        f'"{P.lower()}": "{S}"', f"API_{K}={S}", f"signing-{K.lower()}={S}", f"--{T} {S}", f"Cookie: sid={S}",
        f"?{K.lower()}={S}&x=1", f"https://user:{S}@example.invalid/x", f"https://{S}@example.invalid/x",
        J(("AI", "za")) + S * 2, J(("AK", "IA")) + S.upper(), J(("ey", "J", S, ".ey", "J", S, ".", S)),
        J(("gh", "p_", S, S)), J(("gl", "pat-", S, S)), "123456789:" + "A" * 35,
        f"-----BEGIN {pem}-----\n{S}\n-----END {pem}-----"]
left = [r for r in rows if any(x in redact(r) for x in (S, S.upper(), "A" * 35))]
cut = tail("DB_" + f"PASS={S}", 10)
if left or S[-8:] in cut:
    print(left, cut, file=sys.stderr); sys.exit(1)
if redact("ok - 12 tests passed; see https://example.invalid/a/b") != "ok - 12 tests passed; see https://example.invalid/a/b":
    sys.exit(1)
P

[ "$fail" = 0 ] && printf 'batch-delivery.test.sh: all passed\n' || printf 'batch-delivery.test.sh: FAILED\n' >&2
exit "$fail"
