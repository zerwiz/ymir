#!/usr/bin/env bash
# test_smith_gh_recursion.sh — the smith gh shim never calls itself.
#
# The fault: the shim named itself with a logical `pwd` and compared PATH entries with `pwd -P`, so
# reached through a symlink (the runtime pin is a symlink to a release; `--install` makes <dir>/gh a
# symlink to the shim) the two spellings never matched, the real gh lookup returned the shim, and the
# shim forked itself forever. Each row runs under `timeout`, so a loop fails the test instead of hanging.
#
# Run: bash bin/forge/tests/test_smith_gh_recursion.sh [shim]   ·   exit 0 all pass, 1 a failure.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SHIM="${1:-$ROOT/bin/forge/smith-bin/gh}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; }

# a stub real gh that counts each arrival
mkdir -p "$T/real"
cat >"$T/real/gh" <<GH
#!/usr/bin/env bash
echo hit >>"$T/hits"
echo "REAL \$*"
GH
chmod +x "$T/real/gh"

# a runtime-pin shaped path: a symlinked directory pointing at a release dir holding the shim
mkdir -p "$T/release/bin"; cp "$SHIM" "$T/release/bin/gh"; chmod +x "$T/release/bin/gh"
ln -s "$T/release" "$T/pin"

hits() { [ -f "$T/hits" ] && wc -l <"$T/hits" | tr -d ' ' || echo 0; }
# Runs `gh view 1` from $T (outside a worktree, so the shim passes straight through) with PATH=<dirs>.
run_gh() {  # <path dirs> [env assignments…]
  local dirs="$1"; shift
  (cd "$T" && env "$@" PATH="$dirs:/usr/bin:/bin" timeout 10 gh view 1 2>&1)
}
check() {  # <label> <expected hits> <path dirs>
  local label="$1" want="$2" out rc
  rm -f "$T/hits"
  out="$(run_gh "$3" -u YMIR_SMITH)"; rc=$?
  if [ "$rc" = 0 ] && [ "$(hits)" = "$want" ] && [ "$out" = "REAL view 1" ]; then ok "$label"
  else bad "$label (rc=$rc hits=$(hits) out=$out)"; fi
}

echo "smith gh recursion: reached through a symlinked directory"
check "the pin path (symlinked dir) reaches the stub exactly once" 1 "$T/pin/bin:$T/real"

echo "smith gh recursion: reached through an --install'ed symlink"
mkdir -p "$T/inst-a" "$T/inst-b"
"$T/release/bin/gh" --install "$T/inst-a" >/dev/null || bad "--install failed"
ln -s "$T/inst-a/gh" "$T/inst-b/gh"   # a symlink to a symlink to the shim
check "an installed symlink reaches the stub exactly once" 1 "$T/inst-a:$T/real"
check "a chain of symlinks reaches the stub exactly once" 1 "$T/inst-b:$T/inst-a:$T/pin/bin:$T/real"

echo "smith gh recursion: no real gh on PATH"
# The system dirs may hold a real gh (/usr/bin/gh on most hosts), so this row sees them through a
# mirror that leaves gh out: every other tool resolves, and the shim is the only gh on PATH.
mkdir -p "$T/sys"
for f in /usr/bin/* /bin/*; do
  n="${f##*/}"; [ "$n" = gh ] && continue; [ -e "$T/sys/$n" ] || ln -s "$f" "$T/sys/$n"
done
out="$(cd "$T" && env -u YMIR_SMITH PATH="$T/pin/bin:$T/sys" timeout 10 gh view 1 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "no real gh: exit 2, no hang" || bad "no real gh: rc=$rc (want 2; 124 = a hang) out=$out"
case "$out" in *"no gh on PATH"*|*"re-entered itself"*) ok "no real gh: the message is plain" ;; *) bad "no real gh: message was: $out" ;; esac

echo "smith gh recursion: the guard"
# The guard is keyed to the process: a self-loop (exec keeps the pid) is caught; a nested gh is not.
cat >"$T/loop.sh" <<'LOOP'
#!/usr/bin/env bash
# exec the shim as THIS process, with the guard already naming this pid: a re-entry in the same process
export YMIR_SMITH_GH_PID=$$
exec "$1" view 1
LOOP
out="$(cd "$T" && env -u YMIR_SMITH PATH="$T/pin/bin:$T/real:/usr/bin:/bin" timeout 10 bash "$T/loop.sh" "$T/pin/bin/gh" 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "a shim re-entered in its own process refuses with exit 2" || bad "guard: rc=$rc out=$out"
case "$out" in *"re-entered itself"*) ok "the guard names the fault" ;; *) bad "guard message was: $out" ;; esac

echo "smith gh recursion: a nested gh is legitimate"
# a stub real gh that calls gh again (as an extension, an alias or the pre-push hook does): the inner
# call is a new process, so it passes the guard and reaches the stub a second time
mkdir -p "$T/nest"
cat >"$T/nest/gh" <<GH
#!/usr/bin/env bash
echo hit >>"$T/hits"
if [ "\${1:-}" = outer ]; then gh inner; else echo "REAL \$*"; fi
GH
chmod +x "$T/nest/gh"
rm -f "$T/hits"
out="$(cd "$T" && env -u YMIR_SMITH PATH="$T/pin/bin:$T/nest:/usr/bin:/bin" timeout 10 gh outer 2>&1)"; rc=$?
if [ "$rc" = 0 ] && [ "$(hits)" = 2 ] && [ "$out" = "REAL inner" ]; then ok "a nested gh reaches the stub (2 hits, no refusal)"
else bad "nested gh: rc=$rc hits=$(hits) out=$out"; fi

printf 'smith-gh-recursion: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
