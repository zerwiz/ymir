#!/usr/bin/env bash
# test_gather_refuses_empty.sh — a batch whose errand already shipped by a squash is refused.
#
# The fault it fences (#995): an errand landed on main as a squash, so its branch is no ancestor
# of main and the gather still picked it. The batch merged to main's own tree, passed the gates and
# opened a PR with no change in it. The gather now refuses such a batch (exit 4) before the gates
# and before any push.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
G="$ROOT/bin/forge/gather.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home"; mkdir -p "$HOME"
# plan 290 §3: the planted home claims the planted origin, as test_gather_orders_by_base.sh does.
export YMIR_HOME="$T/ymirhome"; mkdir -p "$YMIR_HOME/hodd/identity" "$YMIR_HOME/hodd/data"
cat >"$YMIR_HOME/hodd/identity/projects.yaml" <<YAML
projects:
- id: planted
  git: { host: local, owner: $(basename "$T"), repo: origin, remote: origin, default_branch: main, auth: none }
YAML
printf '{"heart": "%s", "hosts": {"%s": {"roles": ["dev"]}}}\n' "$(hostname)" "$(hostname)" >"$YMIR_HOME/hodd/data/fleet.json"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }

git init -q --bare -b main "$T/origin.git"
R="$T/repo"; git init -q -b main "$R"; git -C "$R" remote add origin "$T/origin.git"
git -C "$R" config user.email t@example.test; git -C "$R" config user.name t
printf '.yggdrasil/\n' >"$R/.gitignore"; printf 'base\n' >"$R/f"
mkdir -p "$R/bin/forge"; cp "$ROOT/bin/forge/yggdrasil.sh" "$R/bin/forge/"   # the gather makes its worktree with it
git -C "$R" add .gitignore f bin/forge/yggdrasil.sh; git -C "$R" commit -qm "main"; git -C "$R" push -q origin main
# two errands: `sq` shipped as a squash (same content on main, no ancestry); `live` did not
git -C "$R" checkout -q -b eindri/sq; printf 'sq\n' >"$R/sq"; git -C "$R" add sq; git -C "$R" commit -qm "sq errand"
git -C "$R" checkout -q -b eindri/live main; printf 'live\n' >"$R/live"; git -C "$R" add live; git -C "$R" commit -qm "live errand"
git -C "$R" checkout -q main; printf 'sq\n' >"$R/sq"; git -C "$R" add sq; git -C "$R" commit -qm "sq errand (#1)"
git -C "$R" push -q origin main

S="$T/state"; mkdir -p "$S"
GATE="$T/gate.sh"; printf '#!/usr/bin/env bash\ncat >/dev/null\necho ran >>%s/gate.log\n' "$T" >"$GATE"
run() { GATHER_REPO="$R" GATHER_STATE="$S" GATHER_REMOTE=origin GATHER_BASE=main GATHER_SKIP_WELL=1 \
        GATHER_GATES="$GATE" bash "$G" "$@" --no-pr 2>&1; }

out="$(run sq)"; rc=$?
[ "$rc" = 4 ] && ok "a batch that changes nothing exits 4" || bad "an empty batch exited $rc: $out"
case "$out" in *"changes nothing"*) ok "the refusal says the batch changes nothing" ;; *) bad "the refusal is unclear: $out" ;; esac
[ ! -s "$T/gate.log" ] && ok "the gates do not run for an empty batch" || bad "the gates ran for an empty batch"

# the refusal leaves its worktree for the helm, as its help says; the helm removes it
wt="$(printf '%s\n' "$out" | grep -o "the worktree [^,]*" | sed 's/^the worktree //')"
[ -n "$wt" ] && [ -d "$wt" ] && ok "the refusal names its worktree" || bad "the refusal named no worktree: $out"
git -C "$R" worktree remove "$wt" && git -C "$R" branch -q -D "$(basename "$wt" | sed 's#^#yggdrasil/#')" 2>/dev/null
out="$(run sq live)"; rc=$?
[ "$rc" = 0 ] && ok "a batch with one live errand still gathers" || bad "a batch with a live errand exited $rc: $out"
[ -s "$T/gate.log" ] && ok "the gates run for a batch that changes something" || bad "the gates did not run for a live batch"


# the second refusal, before the push: main absorbs the batch's change WHILE the gates run.
# The gate pushes `live` to main once; the catch-up merges it in, and the batch is empty again.
wt="$(printf '%s\n' "$out" | sed -n 's/^gather: batch [^ ]* in //p')"
[ -n "$wt" ] && git -C "$R" worktree remove "$wt" && git -C "$R" branch -q -D "yggdrasil/$(basename "$wt")" 2>/dev/null
MOVE="$T/move-gate.sh"
cat >"$MOVE" <<SH
#!/usr/bin/env bash
cat >/dev/null
[ -e "$T/moved" ] && exit 0
touch "$T/moved"
git -C "$R" checkout -q main && printf 'live\\n' >"$R/live" && git -C "$R" add live \\
  && git -C "$R" commit -qm "live errand (#2)" && git -C "$R" push -q origin main
SH
out="$(GATHER_REPO="$R" GATHER_STATE="$S" GATHER_REMOTE=origin GATHER_BASE=main GATHER_SKIP_WELL=1 \
       GATHER_GATES="$MOVE" bash "$G" live --house h --fleet f 2>&1)"; rc=$?
[ -e "$T/moved" ] && ok "the gate moved main while it ran" || bad "the moving gate never ran: $out"
[ "$rc" = 4 ] && ok "a batch main absorbed during the gates exits 4 before the push" || bad "the absorbed batch exited $rc: $out"
[ -z "$(git -C "$R" ls-remote --heads origin 'refs/heads/yggdrasil/*')" ] && ok "no batch branch is pushed" || bad "a batch branch was pushed"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
