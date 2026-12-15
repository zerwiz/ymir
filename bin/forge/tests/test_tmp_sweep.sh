#!/usr/bin/env bash
# test_tmp_sweep.sh — the temp sweep (bin/forge/tmp_sweep.py, `housekeeping.sh tmp`): old Claude task outputs and finished
# errand scratch go; what a live process holds, a running errand owns, or is fresh stays; a full tmpfs wakes the helm.
# A fake tmp root, a fake /proc and a temp state shelf: nothing real is touched.
set -u
ROOT="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/../../..")"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
TMP="$T/tmp"; PROC="$T/proc"; STATE="$T/state"; UID_="$(id -u)"
mkdir -p "$TMP" "$PROC" "$STATE"
old() { touch -d '-5 days' "$@"; }
mk() { mkdir -p "$(dirname "$1")"; : >"$1"; [ "${2-}" = old ] && old "$1"; return 0; }

# Claude task outputs: old and fresh in one tree
mk "$TMP/claude-$UID_/proj/s1/tasks/a.output" old
mk "$TMP/claude-$UID_/proj/s1/tasks/b.output"                 # fresh
mk "$TMP/claude-$UID_/proj/s2/tasks/c.output" old; old "$TMP/claude-$UID_/proj/s2/tasks" "$TMP/claude-$UID_/proj/s2"   # old folders, nothing fresh
mk "$TMP/claude-$UID_/proj/s3/held.output" old                # old, but a live process holds it open
# errand scratch: finished, running, held, fresh
mk "$TMP/fm-finished/x" old; old "$TMP/fm-finished"
mk "$TMP/fm-running/x" old; old "$TMP/fm-running"
mk "$TMP/ymir-prove-held.AAA/x" old; old "$TMP/ymir-prove-held.AAA"
mk "$TMP/fm-fresh/x"
mk "$TMP/unrelated/x" old; old "$TMP/unrelated"               # not a known scratch folder: never touched
mkdir -p "$TMP/other-user-dir"
printf 'working: busy\n' >"$STATE/running.status"
printf 'done: ok\n' >"$STATE/finished.status"
# the fake /proc: one process holds the open file, one stands in a scratch folder
mkdir -p "$PROC/101/fd" "$PROC/202"
ln -s "$TMP/claude-$UID_/proj/s3/held.output" "$PROC/101/fd/3"
ln -s "$TMP/ymir-prove-held.AAA" "$PROC/202/cwd"
ln -s / "$PROC/202/root"

SWEEP=(python3 -I "$ROOT/bin/forge/tmp_sweep.py" --root "$TMP" --uid "$UID_" --state "$STATE" --proc "$PROC" --days 2)

out="$("${SWEEP[@]}")"; rc=$?
{ [ -e "$TMP/claude-$UID_/proj/s1/tasks/a.output" ] && [ -e "$TMP/fm-finished" ] && [ "$rc" = 0 ]; } && good "without --yes nothing is removed" || bad "dry run removed something" "$out"

"${SWEEP[@]}" --yes >/dev/null
[ ! -e "$TMP/claude-$UID_/proj/s1/tasks/a.output" ] && good "an old Claude task output is removed" || bad "old output kept"
[ -e "$TMP/claude-$UID_/proj/s1/tasks/b.output" ] && good "a fresh Claude task output is kept" || bad "fresh output removed"
[ ! -e "$TMP/claude-$UID_/proj/s2" ] && good "a folder left empty is removed with its old files" || bad "empty folder kept"
[ -e "$TMP/claude-$UID_/proj/s3/held.output" ] && good "a file a live process holds open is kept" || bad "held file removed"
[ ! -e "$TMP/fm-finished" ] && good "a finished errand's scratch folder is removed" || bad "finished scratch kept"
[ -e "$TMP/fm-running" ] && good "a running errand's scratch folder is kept" || bad "running errand scratch removed"
[ -e "$TMP/ymir-prove-held.AAA/x" ] && good "a scratch folder that is a process's working directory is kept" || bad "cwd folder removed"
[ -e "$TMP/fm-fresh/x" ] && good "a fresh scratch folder is kept" || bad "fresh scratch removed"
[ -e "$TMP/unrelated/x" ] && [ -d "$TMP/other-user-dir" ] && good "a folder that is not known scratch is never touched" || bad "unrelated removed"

# THE SIZE BUDGET (plan 436, P-0091): a fresh scratch folder is kept by AGE, and removed by SIZE — oldest
# first — when the temp filesystem is over its cap. A folder that is not known scratch still stays.
TMP2="$T/tmp2"; mkdir -p "$TMP2/fm-new-old" "$TMP2/unrelated" "$TMP2/ymir-soak.cap"
head -c 2M /dev/zero >"$TMP2/fm-new-old/x"
head -c 1M /dev/zero >"$TMP2/unrelated/x"
head -c 1M /dev/zero >"$TMP2/ymir-soak.cap/x"
touch -d '-3 hours' "$TMP2/fm-new-old" "$TMP2/fm-new-old/x"
mkdir -p "$TMP2/claude-$UID_/s/tasks"; head -c 1M /dev/zero >"$TMP2/claude-$UID_/s/tasks/fresh.output"
# a scratch folder a live process holds: it can never leave, so the cap can be over and the sweep must say so
mkdir -p "$TMP2/fm-heldbig"; head -c 2M /dev/zero >"$TMP2/fm-heldbig/big"
mkdir -p "$PROC/303/fd"; ln -s "$TMP2/fm-heldbig/big" "$PROC/303/fd/4"
CAP=(python3 -I "$ROOT/bin/forge/tmp_sweep.py" --root "$TMP2" --uid "$UID_" --state "$STATE" --proc "$PROC")
out="$("${CAP[@]}" --max-gb 100000 --threshold 100)"; rc=$?
{ [ -e "$TMP2/fm-new-old/x" ] && [ -e "$TMP2/unrelated/x" ] && [ -e "$TMP2/claude-$UID_/s/tasks/fresh.output" ] && [ "$rc" = 0 ]; } \
  && good "size cap: under a huge cap nothing fresh is removed" || bad "size cap removed under a huge cap" "$out rc=$rc"
"${CAP[@]}" --max-gb 0.000001 --threshold 100 --yes >/dev/null; rc=$?
{ [ ! -e "$TMP2/fm-new-old" ] && [ ! -e "$TMP2/ymir-soak.cap" ] && [ ! -e "$TMP2/claude-$UID_/s/tasks/fresh.output" ] && [ -e "$TMP2/fm-heldbig/big" ]; } \
  && good "size cap: over the cap the oldest known scratch goes, even when fresh, and a held one stays" || bad "size cap kept fresh scratch or removed a held one"
{ [ -e "$TMP2/unrelated/x" ]; } && good "size cap: a folder that is not known scratch is still never touched" || bad "size cap touched an unrelated folder"
[ "$rc" = 3 ] && good "size cap: held scratch keeps it over the cap, and that exits 3" || bad "size cap exit" "rc=$rc"

# the wake: over the threshold the sweep exits 3, and the job queues one wake, once an hour
"${SWEEP[@]}" --threshold 0 >/dev/null; rc=$?
[ "$rc" = 3 ] && good "inode use over the threshold exits 3" || bad "threshold exit" "rc=$rc"
mkdir -p "$T/runtime/bin/forge" "$T/runtime/bin/time" "$T/runtime/bin/agents" "$T/runtime/bin/vault" "$T/runtime/.pi" "$T/runtime/RULES"
printf '#!/usr/bin/env bash\necho "tmp-sweep[1]{removed,kept_held,kept_running_errand,inode_pct_before,inode_pct_after,threshold}:"\necho "  0,0,0,91.0,91.0,80"\nexit 3\n' >"$T/runtime/bin/forge/housekeeping.sh"
chmod +x "$T/runtime/bin/forge/housekeeping.sh"
cp "$ROOT/bin/time/nornir-job-tmp-sweep.sh" "$T/runtime/bin/time/"; cp "$ROOT/bin/agents/eindri-wake-lib.sh" "$T/runtime/bin/agents/"
cp "$ROOT/bin/vault/hoard-lib.sh" "$T/runtime/bin/vault/"; mkdir -p "$T/runtime/bin/time"; cp "$ROOT/bin/time/sol-lib.sh" "$T/runtime/bin/time/" 2>/dev/null
export YMIR_STATE_DIR="$STATE"
bash "$T/runtime/bin/time/nornir-job-tmp-sweep.sh" >/dev/null 2>&1; rc=$?
bash "$T/runtime/bin/time/nornir-job-tmp-sweep.sh" >/dev/null 2>&1
{ [ "$rc" = 3 ] && [ "$(grep -c "inodes" "$STATE/.wake-queue" 2>/dev/null)" = 1 ]; } \
  && good "the job wakes the helm at 91% inode use, once within the hour" || bad "wake" "rc=$rc $(cat "$STATE/.wake-queue" 2>&1)"

printf '\n%d ok, %d failed\n' "$ok" "$fail"; [ "$fail" = 0 ]
