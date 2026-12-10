#!/usr/bin/env bash
# well-vault-sync --dry-run writes NOTHING (plan 405, F6): no commit, no staged file, no change to the
# log, no export/union/reseed through the log tool, no fetch into the home's refs, no push. And a flag
# the door does not know is refused, so a mistyped `--dry` can never run the real sync.
set -uo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }

mkdir -p "$t/tree/bin/time" "$t/tree/bin/records" "$t/tree/bin/vault"
cp "$root/bin/time/well-vault-sync.sh" "$t/tree/bin/time/"
cp "$root/bin/vault/hoard-lib.sh" "$t/tree/bin/vault/"
# the stand-in log tool records every verb it is asked, and writes like the real one would
cat > "$t/tree/bin/records/mimir-log.sh" <<EOF
#!/bin/sh
echo "\$1" >> "$t/logtool.calls"
[ "\$1" = union ] && cat "\$2" >> "\$YMIR_HOME/hodd/memory/well/episodes.jsonl"
exit 0
EOF
chmod +x "$t/tree/bin/records/mimir-log.sh"

h="$t/home"; log=hodd/memory/well/episodes.jsonl
export YMIR_HOME="$h"; unset YMIR_HOARD YMIR_STATE_DIR BROKK_WELL_BRANCH BROKK_WELL_SYNC_MODE
git init -q --bare --initial-branch=main "$t/origin.git"
git init -q "$h"; git -C "$h" symbolic-ref HEAD refs/heads/main
git -C "$h" config user.email t@t; git -C "$h" config user.name t
mkdir -p "$h/$(dirname "$log")"; printf '{"n":1}\n' > "$h/$log"
git -C "$h" add "$log"; git -C "$h" commit -qm base
git -C "$h" remote add origin "$t/origin.git"; git -C "$h" push -q origin main
# origin moves ahead (another seat published), and this seat has a line of its own
git clone -q "$t/origin.git" "$t/other"; git -C "$t/other" config user.email t@t; git -C "$t/other" config user.name t
printf '{"n":"other"}\n' >> "$t/other/$log"; git -C "$t/other" commit -qam other; git -C "$t/other" push -q origin main
printf '{"n":"mine"}\n' >> "$h/$log"
git -C "$h" fetch -q origin   # a real run fetched earlier; the dry run itself fetches nothing

before_head="$(git -C "$h" rev-parse HEAD)"
before_log="$(sha256sum "$h/$log" | cut -d' ' -f1)"
before_refs="$(git -C "$h" for-each-ref --format='%(refname) %(objectname)')"
before_remote="$(git -C "$t/origin.git" rev-parse main)"

for mode in pull push sync; do
  : > "$t/logtool.calls"
  out="$(bash "$t/tree/bin/time/well-vault-sync.sh" --mode "$mode" --dry-run 2>&1)"; rc=$?
  [ "$rc" = 0 ] && ok "$mode --dry-run exits 0" || bad "$mode --dry-run exit $rc: $out"
  [ "$(git -C "$h" rev-parse HEAD)" = "$before_head" ] && ok "$mode --dry-run made no commit" || bad "$mode --dry-run committed"
  [ -z "$(git -C "$h" diff --cached --name-only)" ] && ok "$mode --dry-run staged nothing" || bad "$mode --dry-run staged: $(git -C "$h" diff --cached --name-only)"
  [ "$(sha256sum "$h/$log" | cut -d' ' -f1)" = "$before_log" ] && ok "$mode --dry-run left the log as it was" || bad "$mode --dry-run changed the log"
  [ ! -s "$t/logtool.calls" ] && ok "$mode --dry-run asked the log tool for nothing" || bad "$mode --dry-run ran: $(tr '\n' ' ' < "$t/logtool.calls")"
  [ "$(git -C "$h" for-each-ref --format='%(refname) %(objectname)')" = "$before_refs" ] && ok "$mode --dry-run moved no ref (no fetch)" || bad "$mode --dry-run moved a ref"
  [ "$(git -C "$t/origin.git" rev-parse main)" = "$before_remote" ] && ok "$mode --dry-run pushed nothing" || bad "$mode --dry-run pushed"
  printf '%s' "$out" | grep -qi 'dry-run' && ok "$mode --dry-run says it is a dry run" || bad "$mode --dry-run output: $out"
done

out="$(bash "$t/tree/bin/time/well-vault-sync.sh" --mode pull --dry-run 2>&1)"
printf '%s' "$out" | grep -q 'would take 1 line' && ok "the dry run names what a pull would take from origin" || bad "pull dry-run report: $out"

out="$(bash "$t/tree/bin/time/well-vault-sync.sh" --mode sync --dry 2>&1)"; rc=$?
[ "$rc" = 2 ] && ok "an unknown flag (--dry) is refused with exit 2" || bad "--dry ran with exit $rc: $out"
[ "$(git -C "$h" rev-parse HEAD)" = "$before_head" ] && ok "the refused flag committed nothing" || bad "--dry committed"

[ "$fail" = 0 ] && echo "PASS well-vault-sync --dry-run writes nothing" || { echo "FAIL well-vault-sync --dry-run"; exit 1; }
