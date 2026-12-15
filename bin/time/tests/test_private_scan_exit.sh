#!/usr/bin/env bash
# test_private_scan_exit.sh — a finding is work in the queue, not a broken job; a scan that cannot run still says so.
#
# WHY (2026-11-20). The sweep is scheduled twice a day and exited 1 whenever it found anything, so every finding rang
# the operator's phone as a cron FAILURE — sixty-three of them, all his own domain names written into the public tree
# — twice a day, for as long as nobody had time to triage. The findings are already written where work lives: the
# queue and the brief. A scan that RAN now exits 0; a scan that could not run exits 2 and names the fault.
#
# Everything runs against a fixture: a throwaway repository whose engine, notifier and spawner are stubs, so no
# errand is ever raised and the real tree is never swept.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/time/nornir-job-private-scan.sh"
pass=0; fail=0
ok() { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=$((fail+1)); }
rc_is() { local want=$1 got=$2 label=$3; [ "$got" = "$want" ] && ok "$label (rc=$got)" || bad "$label (wanted rc=$want, got $got)"; }
has() { local needle=$1 file=$2 label=$3; grep -q -- "$needle" "$file" 2>/dev/null && ok "$label" || bad "$label" "no \"$needle\" in $file"; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
REPO="$T/repo"; HOME_DIR="$T/home"
mkdir -p "$REPO/bin/gates" "$REPO/bin/vault" "$REPO/bin/forge" "$REPO/bin/notify" "$REPO/bin/agents" \
         "$HOME_DIR/hodd" "$HOME_DIR/state"
git init -q "$REPO"
printf 'stub\n' >"$REPO/stub.txt"
git -C "$REPO" add stub.txt
git -C "$REPO" -c user.email=t@example.org -c user.name=t commit -qm stub

# the home resolver, as the real one is asked
cat >"$REPO/bin/vault/hoard-lib.sh" <<'LIB'
ymir_home_root() { printf '%s' "$YMIR_HOME"; }
LIB
# the warden lib: this fixture machine may act
cat >"$REPO/bin/forge/warden-lib.sh" <<'LIB'
warden_begin() { return 0; }
warden_require_door() { return 0; }
LIB
# the ONE engine, stubbed to report exactly one finding
cat >"$REPO/bin/gates/agnostic-audit.sh" <<'AUD'
#!/usr/bin/env bash
printf 'leaked-in-the-tree.txt:1\n'
printf '  "x","1","1","27","0"\n'
exit 1
AUD
chmod +x "$REPO/bin/gates/agnostic-audit.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$REPO/bin/notify/send.sh"; chmod +x "$REPO/bin/notify/send.sh"
# the spawner is a stub on purpose: a test must never raise an errand
cat >"$REPO/bin/agents/einherjar-spawn.sh" <<'SPAWN'
#!/usr/bin/env bash
printf 'would-spawn %s\n' "$*" >&2
exit 0
SPAWN
chmod +x "$REPO/bin/agents/einherjar-spawn.sh"

run() { YMIR_REPO="$REPO" YMIR_HOME="$HOME_DIR" timeout 120 bash "$DOOR" "$@" 2>&1; }

# ── 1 · scheduled, with a finding: work is queued, and the job is not a failure ──
out="$(run)"; rc=$?
rc_is 0 "$rc" "a scheduled scan with findings exits 0"
case "$out" in *"1 finding(s)"*) ok "it prints the count" ;; *) bad "it prints the count" "$out" ;; esac
has "1 finding(s)" "$HOME_DIR/state/private-scan/queue.md" "the queue carries the finding"
has "twice-daily sweep found 1 thing" "$HOME_DIR/hodd/data/private-scan/brief.md" "the brief is written for the errand"

# ── 2 · the same finding, for a caller that gates ──
out="$(run --fail-on-findings)"; rc=$?
rc_is 1 "$rc" "--fail-on-findings turns a finding into exit 1"

# ── 3 · --report says the same thing and is not a failure either ──
out="$(run --report)"; rc=$?
rc_is 0 "$rc" "--report with findings exits 0"

# ── 4 · a scan that cannot run is still non-zero, and names the fault ──
out="$(YMIR_REPO="$REPO" YMIR_HOME="" timeout 60 bash "$DOOR" 2>&1)"; rc=$?
rc_is 2 "$rc" "no home to write the queue to"
case "$out" in *"no Ymir home resolves"*) ok "it names the fault" ;; *) bad "it names the fault" "$out" ;; esac

# ── 5 · a missing repository is also a scan that cannot run ──
out="$(YMIR_REPO="$T/nowhere" YMIR_HOME="$HOME_DIR" timeout 60 bash "$DOOR" 2>&1)"; rc=$?
rc_is 2 "$rc" "no repository at the named path"

# ── 6 · clean is still clean, and still silent about failure ──
cat >"$REPO/bin/gates/agnostic-audit.sh" <<'AUD'
#!/usr/bin/env bash
printf ''
exit 0
AUD
chmod +x "$REPO/bin/gates/agnostic-audit.sh"
out="$(run)"; rc=$?
rc_is 0 "$rc" "a clean scan exits 0"
case "$out" in *clean*) ok "it says clean" ;; *) bad "it says clean" "$out" ;; esac

# ── 7 · one seat at a time; a seat is closed by its errand's RECORD, through the house reaper ─────────────────
# MEASURED 2026-12-03: the guard grepped the command LINE, so an idle seat in the worktree (whose worktree is its CWD,
# never on its command line) never held it: twelve sweeps left seven idle shells. The judge (2026-12-04): herdr's
# `done` means the agent ended its TURN, not its work — so a close is licensed only by a terminal record, never on
# needs-decision, never on working, and only through bin/seat/seat-reap.sh. herdr is stubbed as the one witness of a
# seat (read through the real herdr-agents.py), and the reaper is stubbed to record what it was handed.
cat >"$REPO/bin/gates/agnostic-audit.sh" <<'AUD'
#!/usr/bin/env bash
printf 'leaked-in-the-tree.txt:1\n'
printf '  "x","1","1","27","0"\n'
exit 1
AUD
chmod +x "$REPO/bin/gates/agnostic-audit.sh"
mkdir -p "$T/bin" "$REPO/bin/seat"
cp "$ROOT/bin/seat/herdr-agents.py" "$REPO/bin/seat/herdr-agents.py"
SEATS_FILE="$T/seats.json"; REAP_LOG="$T/reaped.log"; export SEATS_FILE REAP_LOG
cat >"$T/bin/herdr" <<'HDR'
#!/usr/bin/env bash
# stub: `herdr agent list` prints the seats this test declares; any close is a test failure (the reaper closes)
if [ "${1:-}" = pane ] && [ "${2:-}" = close ]; then printf 'DIRECT-CLOSE %s\n' "${3:-}" >>"$REAP_LOG"; exit 0; fi
printf '{"result":{"agents":%s}}\n' "$(cat "$SEATS_FILE")"
HDR
chmod +x "$T/bin/herdr"
cat >"$REPO/bin/seat/seat-reap.sh" <<'REAP'
#!/usr/bin/env bash
# stub reaper: records the hand-off and retires the seat (REAP_KEEPS=1: it keeps it, as during its idle grace)
printf 'reap %s\n' "$*" >>"$REAP_LOG"
[ "${REAP_KEEPS:-0}" = 1 ] && { printf '  "private-scan","w9","w9:p1","refused: finished-idle — grace not yet elapsed"\n'; exit 1; }
printf '[]' >"$SEATS_FILE"
printf '  "private-scan","w9","w9:p1","retired"\n'
REAP
chmod +x "$REPO/bin/seat/seat-reap.sh"
WT="$REPO/.yggdrasil/private-scan"
STATUS="$HOME_DIR/state/private-scan.status"
seat() { printf '[{"pane_id":"%s","agent_status":"%s","cwd":"%s","foreground_cwd":"%s"}]' "$1" "$2" "$3" "${4:-$3}" >"$SEATS_FILE"; }
sweep() { : >"$REAP_LOG"; out="$(PATH="$T/bin:$PATH" run)"; rc=$?; }

# a working seat holds, whatever the record says
printf 'done: finished\n' >"$STATUS"; seat w9:p1 working "$WT"; sweep
rc_is 0 "$rc" "a living seat does not fail the sweep"
case "$out" in *"not seating another"*) ok "a working seat stops a second errand" ;; *) bad "a working seat stops a second errand" "$out" ;; esac
case "$out" in *would-spawn*) bad "a working seat raises nothing" "$out" ;; *) ok "a working seat raises nothing" ;; esac
[ -s "$REAP_LOG" ] && bad "a working seat is never handed to the reaper" "$(cat "$REAP_LOG")" || ok "a working seat is never handed to the reaper"

# herdr says done, but the record says needs-decision: kept, never closed (the 2026-11-18 errand stopped exactly there)
printf 'needs-decision: waits for his word\n' >"$STATUS"; seat w9:p1 done "$WT"; sweep
case "$out" in *"needs-decision"*"not seating another"*) ok "a needs-decision seat is kept, and said so" ;; *) bad "a needs-decision seat is kept, and said so" "$out" ;; esac
[ -s "$REAP_LOG" ] && bad "a needs-decision seat is never closed" "$(cat "$REAP_LOG")" || ok "a needs-decision seat is never closed"

# herdr says done, the record says working: the turn ended, the work did not — kept, and said so
printf 'working: launched\n' >"$STATUS"; seat w9:p1 done "$WT"; sweep
case "$out" in *"record says working"*"not seating another"*) ok "done-but-not-finished is kept, and said so" ;; *) bad "done-but-not-finished is kept, and said so" "$out" ;; esac
[ -s "$REAP_LOG" ] && bad "herdr's done alone closes nothing" "$(cat "$REAP_LOG")" || ok "herdr's done alone closes nothing"

# a terminal record with an idle seat: handed to the reaper (not closed here), and the fresh errand is raised
printf 'done: opened PR\n' >"$STATUS"; seat w9:p2 idle "$WT"; sweep
has "reap private-scan" "$REAP_LOG" "a finished seat is handed to seat-reap"
grep -q DIRECT-CLOSE "$REAP_LOG" && bad "the sweep closes no pane itself" "$(cat "$REAP_LOG")" || ok "the sweep closes no pane itself"
case "$out" in *"seat-reap: "*retired*) ok "what was closed is printed" ;; *) bad "what was closed is printed" "$out" ;; esac
case "$out" in *"seating an errand"*) ok "the fresh errand is raised" ;; *) bad "the fresh errand is raised" "$out" ;; esac

# the reaper keeps it (its idle grace): the sweep holds rather than doubling it
printf 'failed: x\n' >"$STATUS"; seat w9:p2 blocked "$WT"; REAP_KEEPS=1 sweep
case "$out" in *"seat-reap kept it"*"not seating another"*) ok "a seat the reaper keeps still holds the sweep" ;; *) bad "a seat the reaper keeps still holds the sweep" "$out" ;; esac

# a seat that cd'd inside its worktree is still its seat (foreground cwd)
printf 'working: launched\n' >"$STATUS"; seat w9:p4 working "$REPO" "$WT"; sweep
case "$out" in *"not seating another"*) ok "a seat matched by its foreground cwd holds" ;; *) bad "a seat matched by its foreground cwd holds" "$out" ;; esac

# and a seat in ANOTHER worktree is not this job's seat
seat w9:p3 idle "$REPO/.yggdrasil/something-else"; sweep
case "$out" in *"seating an errand"*) ok "another worktree's seat holds nothing here" ;; *) bad "another worktree's seat holds nothing here" "$out" ;; esac

# ── 8 · the excludes hold whatever cwd the clock runs from (2026-12-15) ─────────────────────────
# Nornir runs a row with cwd = the home, not the repository. ripgrep matches `-g` globs against that
# cwd, so `!bin/gates/guards/**` did not exclude the ward that spells a key-shaped example as bait. A
# guard file is planted and the sweep is run from outside the repo: it must stay excluded.
mkdir -p "$REPO/bin/gates/guards"
printf 'example AKIAIOSFODNN7EXAMPLE\n' >"$REPO/bin/gates/guards/bait-guard.sh"
cat >"$REPO/bin/gates/agnostic-audit.sh" <<'AUD'
#!/usr/bin/env bash
printf ''
exit 0
AUD
chmod +x "$REPO/bin/gates/agnostic-audit.sh"
out="$(cd "$T" && YMIR_REPO="$REPO" YMIR_HOME="$HOME_DIR" timeout 120 bash "$DOOR" --report 2>&1)"; rc=$?
rc_is 0 "$rc" "a sweep from another cwd runs"
case "$out" in *bait-guard.sh*) bad "the guards directory stays excluded from another cwd" "$out" ;; *) ok "the guards directory stays excluded from another cwd" ;; esac
case "$out" in *clean*) ok "the sweep is clean with only an excluded guard" ;; *) bad "the sweep is clean with only an excluded guard" "$out" ;; esac

printf 'private-scan-exit: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
