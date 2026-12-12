#!/usr/bin/env bash
# A worktree made on ANY road carries no second extension home, and --check says so (plan 405, F5).
#
# Measured 2026-12-10: an errand's worktree was made by herdr-run's RE-ATTACH road (a plain
# `git worktree add <path> yggdrasil/<id>` for a branch that already existed), which skips the
# sparse exclusion `yggdrasil.sh create` applies — so the worktree carried its own `.pi/extensions`
# next to the settings-named tree, and a pi seated there loaded every extension twice. The gate that
# should have said so, `valknut-load.sh --check`, died first on `YMIR_RUNTIME_ROOT: unbound variable`.
#   1. --check never dies on an unresolved runtime root (it resolves it through runtime-root.sh);
#   2. --seal applies the sparse exclusion to a worktree of the seated repository (state -> shared),
#      is idempotent, and refuses a worktree whose own .pi/extensions carries local edits;
#   3. herdr-run's re-attach road seals the worktree it makes.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }
G=(env GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t git)

R="$t/repo"
mkdir -p "$R/.pi/extensions" "$R/bin/pi" "$R/bin/seat" "$R/bin/vault" "$R/RULES"
echo 'export default 1' > "$R/.pi/extensions/one.ts"
echo 'agents' > "$R/.pi/agents-placeholder.txt"
echo 'rule' > "$R/RULES/13-pi-extensions.md"
printf '#!/usr/bin/env bash\n' > "$R/bin/pi/syn-watch-arm.sh"; chmod +x "$R/bin/pi/syn-watch-arm.sh"
for f in bin/seat/valknut-load.sh bin/seat/runtime-roots.py bin/seat/runtime-root.sh bin/vault/hoard-lib.sh; do
  [ -f "$root/$f" ] && cp "$root/$f" "$R/$f"
done
chmod +x "$R/bin/seat/valknut-load.sh"
( cd "$R" && git init -q -b main . && git add -A && "${G[@]}" commit -qm init ) >/dev/null 2>&1

mkdir -p "$t/ext-home"; printf '%s\n' "$R" > "$t/ext-home/.ymir-root"
printf '{"extensions": ["%s"]}\n' "$R/.pi/extensions" > "$t/settings.json"
loader() {  # <tree> <args...> — the tree's own loader, hermetic homes
  local tree="$1"; shift
  ( cd "$tree" && env -u YMIR_RUNTIME_ROOT -u YMIR_RUNTIME_SOURCE HOME="$t/home" YMIR_HOME="$t/ymirhome" \
      PI_EXT_HOME="$t/ext-home" PI_SETTINGS="$t/settings.json" bash "$tree/bin/seat/valknut-load.sh" "$@" 2>&1 )
}
state_of() { loader "$1" --ext-home | sed -n '2p' | cut -d'"' -f4; }
mkdir -p "$t/home" "$t/ymirhome"

# ── 1. --check runs to its verdict ────────────────────────────────────────────
out="$(loader "$R" --check)"
printf '%s' "$out" | grep -q 'unbound variable' && bad "--check died: $(printf '%s' "$out" | grep -m1 unbound)" \
  || ok "--check does not die on an unresolved runtime root"
printf '%s' "$out" | grep -q 'valknut-load --check' && ok "--check reaches its verdict line" || bad "--check gave no verdict"

# ── 2. the re-attach road (a plain worktree add) and --seal ───────────────────
"${G[@]}" -C "$R" branch -q yggdrasil/proof
git -C "$R" worktree add -q "$R/.yggdrasil/proof" yggdrasil/proof >/dev/null 2>&1
W="$R/.yggdrasil/proof"
[ "$(state_of "$W")" = shared-copy ] && ok "a plain worktree add leaves a second home (shared-copy)" || bad "fixture: state $(state_of "$W")"
out="$(loader "$W" --check)"
printf '%s' "$out" | grep -q 'unbound variable' && bad "--check died inside the worktree" || ok "--check runs inside the worktree"
printf '%s' "$out" | grep -q 'carries its OWN' && ok "--check names the worktree's second home" || bad "--check missed the second home"

out="$(loader "$W" --seal)"; rc=$?
[ "$rc" = 0 ] && ok "--seal succeeds on a clean worktree" || bad "--seal exit $rc: $out"
[ "$(state_of "$W")" = shared ] && ok "after --seal the worktree is ONE home (shared)" || bad "after seal: $(state_of "$W")"
[ -z "$(git -C "$W" status --porcelain)" ] && ok "the seal is sparse, not deleted files (status clean)" || bad "seal left the tree dirty"
out="$(loader "$W" --seal)"; rc=$?
[ "$rc" = 0 ] && ok "--seal is idempotent" || bad "a second --seal failed: $out"

"${G[@]}" -C "$R" branch -q yggdrasil/edited
git -C "$R" worktree add -q "$R/.yggdrasil/edited" yggdrasil/edited >/dev/null 2>&1
E="$R/.yggdrasil/edited"
echo 'export default 2' >> "$E/.pi/extensions/one.ts"
out="$(loader "$E" --seal)"; rc=$?
[ "$rc" != 0 ] && ok "--seal refuses a worktree whose extensions carry local edits" || bad "--seal sealed over local edits"
grep -q 'export default 2' "$E/.pi/extensions/one.ts" 2>/dev/null && ok "the local edit is kept" || bad "the local edit was lost"

out="$(loader "$R" --seal)"; rc=$?
[ "$rc" = 0 ] && [ -d "$R/.pi/extensions" ] && ok "--seal in the seated tree itself changes nothing" || bad "--seal in the seat: rc $rc, $out"

# ── 2b. the seated tree reached through a symlink is the seated tree (heimdall, 2026-12-12) ──
# The seat root is recorded as the release's real path and the check is run from ~/ymir-runtime, a symlink to it;
# the two spellings must not make the pin "a worktree of the seat that carries its OWN .pi/extensions".
ln -s "$R" "$t/runtime-link"
st="$(state_of "$t/runtime-link")"
[ "$st" = own ] && ok "the seated tree through a symlink is its own home, not a shared copy" || bad "through a symlink the seat reads: $st"
loader "$t/runtime-link" --check | grep -q "carries its OWN" && bad "--check through a symlink blames the pin for its own extensions" \
  || ok "--check through a symlink does not blame the pin"

# ── 3. herdr-run's re-attach road seals ───────────────────────────────────────
sed -n '/show-ref --verify --quiet "refs\/heads\/yggdrasil\/\$NAME"/,/^        else/p' "$root/bin/seat/herdr-run.sh" \
  | grep -q 'valknut-load.sh" --seal' && ok "herdr-run's re-attach road seals the worktree it makes" \
  || bad "herdr-run's re-attach road does not seal"

[ "$fail" = 0 ] && echo "PASS every worktree road leaves one extension home" || { echo "FAIL valknut worktree seal"; exit 1; }
