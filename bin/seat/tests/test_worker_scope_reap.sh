#!/usr/bin/env bash
# test_worker_scope_reap.sh — a worker stands in its own scope under the build ceiling, and what it leaves dies
# with it (plan 421, phases 1 and 2).
#
#   · agent-scope.sh --ceiling --errand puts the worker in a scope with CPUWeight 20, the quota and IOWeight 20,
#     runs it at nice 15, names its scope in YMIR_CEILING_SCOPE, and records errand, lead and pane
#   · build-nice.sh inside that worker keeps the step in the worker's scope (so it is reaped with it)
#   · IDLE: the agent (the harness and its tool servers) stays; a browser anywhere in the scope, a test server a
#     shell tool left running, and a daemon that left its process group (setsid, reparented to systemd) are stopped
#   · a pane herdr reports `working` is never touched, idle or not
#   · a browser that leaves the cgroup for a scope of its own (Chromium does) is still found, by its parent
#   · ENDED: when the lead is gone, everything left in the scope is stopped, and an orphan that left both the cgroup
#     and its parent is found by its environment (YMIR_CEILING_SCOPE); the empty record goes
#   · a status that is not known (no pane, a pane herdr does not list, an empty or unreadable agents file) is never
#     read as idle: everything is left running
#   · a browser that cleared its environment and lost its parent is found by the worker's worktree (its cwd) — but
#     an older one in the same worktree, started before the worker, is not, and a primary checkout (a .git
#     directory) is never taken as a worker's worktree
#   · `scopes stop <errand>` (the seat closed) empties that errand's scope and no other
#   · agent-scope.sh adopt puts an already-running process and its children in a ceiling scope
# Fenced: the records live in the test's temp dir; only processes this test started, inside scopes this test made,
# are signalled; the trap kills what is left of them by pid. Clean skip where no systemd user manager answers.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
S="$ROOT/bin/seat/agent-scope.sh"
E="$ROOT/bin/seat/errand-procs.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/worker-scope.XXXXXX")"
export YMIR_AGENT_SCOPE_RECORDS="$TMP/records"
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
up()  { kill -0 "$1" 2>/dev/null && [ "$(sed 's/.*) //' "/proc/$1/stat" 2>/dev/null | cut -d' ' -f1)" != Z ]; }   # a zombie is not up
cg()  { sed -n 's/^0:://p' "/proc/$1/cgroup" 2>/dev/null; }
procs_of() { cat "/sys/fs/cgroup$1/cgroup.procs" 2>/dev/null; }
CGS=(); MINE=()
cleanup() {   # kill only what this test started: its pids by number, and what stands in the scopes it made
  local c p
  for p in "${MINE[@]}"; do   # by number, and only while it is still this test's (a reused pid is not)
    [ -n "$p" ] && { tr '\0' ' ' <"/proc/$p/cmdline"; } 2>/dev/null | grep -qE 'sleep 9[12][0-9]|chrome-headless-shell 9[23]|harness\.py|mcp\.py|agent-scope|wait' \
      && kill -9 "$p" 2>/dev/null  # kill: a test process that ignored TERM
  done
  for c in "${CGS[@]}"; do
    case "$c" in */ymir-test-*-"$$".scope) ;; *) continue ;; esac   # never a cgroup this test did not make
    for p in $(procs_of "$c"); do kill -9 "$p" 2>/dev/null; done  # kill: stragglers in the test scope
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

if ! command -v systemd-run >/dev/null 2>&1 || ! systemctl --user show-environment >/dev/null 2>&1; then
  printf 'ok    clean skip — no systemd user manager on this host\nPASS  test_worker_scope_reap\n'; exit 0
fi

wait_for() { local i; for i in $(seq 1 50); do eval "$1" && return 0; sleep 0.1; done; return 1; }

# ── a worker shaped like a real Claude seat: the harness (python) with
#      · a tool server behind a launcher (python, not a shell) that runs a helper (kept) and a browser (stopped)
#      · a shell tool command that left a test server running in the background (stopped, with its shell)
#      · a daemon that left its process group (setsid -f: reparented to systemd — a test gateway; stopped) ──────────
cp "$(command -v sleep)" "$TMP/chrome-headless-shell"     # a "browser": its name is what the reaper reads
cat >"$TMP/mcp.py" <<'PY'
import subprocess, sys, time
h = subprocess.Popen(["sleep", "921"])
b = subprocess.Popen([sys.argv[2], "923"])
open(sys.argv[1] + ".mcp", "w").write(f"{h.pid} {b.pid}")
time.sleep(922)
PY
cat >"$TMP/harness.py" <<'PY'
import os, subprocess, sys, time
w, tmp = sys.argv[1], os.path.dirname(sys.argv[1])
open(w + ".nice", "w").write(open("/proc/self/stat").read().rsplit(")", 1)[1].split()[16])
mcp = subprocess.Popen(["python3", tmp + "/mcp.py", w, tmp + "/chrome-headless-shell"])
tool = subprocess.Popen(["bash", "-c", "sleep 911 & echo $! > " + w + ".server; wait"])
subprocess.run(["setsid", "-f", "bash", "-c", "echo $$ > " + w + ".daemon; exec sleep 912"])
open(w + ".srv", "w").write(f"{mcp.pid} {tool.pid}")
time.sleep(913)
PY

# the worker's worktree, and a browser of the operator's that was already running there before the worker came
mkdir -p "$TMP/wt"; printf 'gitdir: %s\n' "$TMP/x" >"$TMP/wt/.git"
(cd "$TMP/wt" && env -i setsid -f "$TMP/chrome-headless-shell" 931 </dev/null >/dev/null 2>&1)
wait_for '[ -n "$(pgrep -f "^$TMP/chrome-headless-shell 931")" ]'; older="$(pgrep -f "^$TMP/chrome-headless-shell 931")"; MINE+=("$older")
sleep 1.2

u1="ymir-test-worker-$$"
"$S" --ceiling --errand "t-$$" --pane "pane-$$" --cwd "$TMP/wt" --name "$u1" -- python3 "$TMP/harness.py" "$TMP/w1" >/dev/null 2>&1 &
lead=$!; MINE+=("$lead")
wait_for '[ -s "$TMP/w1.srv" ] && [ -s "$TMP/w1.daemon" ] && [ -s "$TMP/w1.server" ] && [ -s "$TMP/w1.mcp" ]' || bad "the fake worker came up"
CGS+=("$(cg "$lead")")
read -r mcp tool <"$TMP/w1.srv"; read -r helper browser <"$TMP/w1.mcp"
server="$(cat "$TMP/w1.server")"; daemon="$(cat "$TMP/w1.daemon")"
srv="$mcp"
MINE+=("$lead" "$mcp" "$tool" "$helper" "$browser" "$server" "$daemon")
wait_for 'up "$daemon" && [ "$(cut -d" " -f4 /proc/$daemon/stat)" != "$lead" ]'

case "$(cg "$lead")" in */"$u1.scope") ok "the worker stands in its own scope ($u1.scope)" ;; *) bad "worker cgroup: $(cg "$lead")" ;; esac
[ "$(cg "$daemon")" = "$(cg "$lead")" ] && ok "a daemon that left its process group is still in the worker's scope" || bad "daemon cgroup: $(cg "$daemon")"
props="$(systemctl --user show -p CPUWeight -p IOWeight -p CPUQuotaPerSecUSec "$u1.scope")"
printf '%s' "$props" | grep -q '^CPUWeight=20$' && printf '%s' "$props" | grep -q '^IOWeight=20$' \
  && ! printf '%s' "$props" | grep -q '^CPUQuotaPerSecUSec=infinity$' && ok "the scope carries the ceiling ($(printf '%s' "$props" | tr '\n' ' '))" \
  || bad "scope props: $props"
[ "$(cat "$TMP/w1.nice")" -ge 15 ] 2>/dev/null && ok "the worker runs at nice 15" || bad "worker nice: $(cat "$TMP/w1.nice" 2>/dev/null)"
grep -q "^errand=t-$$\$" "$TMP/records/$u1.scope" && grep -q "^lead=$lead\$" "$TMP/records/$u1.scope" \
  && grep -q "^pane=pane-$$\$" "$TMP/records/$u1.scope" && ok "the scope is recorded: errand, lead, pane" \
  || bad "record: $(cat "$TMP/records/$u1.scope" 2>/dev/null)"
inside="$(tr '\0' '\n' <"/proc/$lead/environ" | sed -n 's/^YMIR_CEILING_SCOPE=//p')"
[ "$inside" = "$u1.scope" ] && ok "the worker's scope is named to it (YMIR_CEILING_SCOPE)" || bad "YMIR_CEILING_SCOPE: $inside"

# build-nice inside the worker stays in the worker's scope
bcg="$(YMIR_CEILING_SCOPE="$u1.scope" python3 - "$lead" "$ROOT/bin/agents/build-nice.sh" <<'PY'
import os, subprocess, sys
# join the worker's cgroup the way any of its children stands in it, then run a step through build-nice
open("/sys/fs/cgroup" + open(f"/proc/{sys.argv[1]}/cgroup").read().split("::", 1)[1].strip() + "/cgroup.procs", "w").write(str(os.getpid()))
print(subprocess.run([sys.argv[2], "--", "sh", "-c", "sed -n 's/^0:://p' /proc/self/cgroup"], capture_output=True, text=True).stdout.strip())
PY
)"
[ "$bcg" = "$(cg "$lead")" ] && ok "build-nice inside a worker keeps the step in the worker's scope" || bad "build-nice inside: $bcg"

# the browser leaves the worker's cgroup for a scope of its own, as Chromium does for itself through the user manager
ue="ymir-test-escape-$$"
"$S" adopt --name "$ue" "$browser" >/dev/null 2>&1
wait_for 'case "$(cg "$browser")" in */"$ue.scope") true ;; *) false ;; esac'
CGS+=("$(cg "$browser")")
case "$(cg "$browser")" in */"$ue.scope") ok "the browser escaped into its own scope ($ue.scope), still the tool server's child" ;; *) bad "escape: $(cg "$browser")" ;; esac

# a WORKING pane is never touched
printf '[{"pane_id":"pane-%s","agent_status":"working"}]' "$$" >"$TMP/agents.json"
python3 "$E" scopes reap --idle-secs 0 --agents "$TMP/agents.json" --grace 1 >"$TMP/out.working"
up "$browser" && up "$daemon" && up "$server" && grep -q '"working",0' "$TMP/out.working" && ok "a working pane is left alone" \
  || bad "working: $(cat "$TMP/out.working")"

# an UNKNOWN status is never read as idle (#1140 judge, round 1): a record with no pane, a pane herdr does not list
# (a tmux seat), and an agents file that is empty or unreadable all leave everything running, even past the idle time
rec="$TMP/records/$u1.scope"; cp "$rec" "$TMP/rec.kept"
unknown_kept() {  # <name> <agents file> — the reap at idle 0 must stop nothing
  python3 "$E" scopes reap --idle-secs 0 --agents "$2" --grace 1 >"$TMP/out.unknown"
  sleep 0.3
  up "$browser" && up "$daemon" && up "$server" && grep -q '"unknown",0' "$TMP/out.unknown" && ok "UNKNOWN is untouched: $1" \
    || bad "unknown ($1): $(cat "$TMP/out.unknown")"
}
printf '[{"pane_id":"pane-%s","agent_status":"idle"}]' "$$" >"$TMP/agents.json"
sed 's/^pane=.*/pane=/' "$TMP/rec.kept" >"$rec"
unknown_kept "a record with no pane" "$TMP/agents.json"
sed 's/^pane=.*/pane=tmux:ymir:t/' "$TMP/rec.kept" >"$rec"
unknown_kept "a tmux pane herdr does not list" "$TMP/agents.json"
cp "$TMP/rec.kept" "$rec"
: >"$TMP/agents.empty"
unknown_kept "an empty agents file" "$TMP/agents.empty"
printf 'herdr: timed out\n' >"$TMP/agents.bad"
unknown_kept "an unreadable agents file" "$TMP/agents.bad"
unknown_kept "no agents file at all" "$TMP/agents.none"

# IDLE: the agent stays, what it started goes
printf '[{"pane_id":"pane-%s","agent_status":"idle"}]' "$$" >"$TMP/agents.json"
python3 "$E" scopes reap --idle-secs 3600 --agents "$TMP/agents.json" --grace 1 >"$TMP/out.fresh"
up "$browser" && grep -q '"live",0' "$TMP/out.fresh" && ok "an idle worker inside the idle time keeps everything" || bad "fresh: $(cat "$TMP/out.fresh")"
python3 "$E" scopes reap --idle-secs 0 --agents "$TMP/agents.json" --grace 1 >"$TMP/out.idle"
wait_for '! up "$browser" && ! up "$daemon" && ! up "$server"'
! up "$browser" && ok "IDLE: the headless browser (under a tool server) is stopped" || bad "browser still runs: $(cat "$TMP/out.idle")"
! up "$server" && ! up "$tool" && ok "IDLE: a test server a shell tool left running is stopped, with its shell" || bad "server still runs: $(cat "$TMP/out.idle")"
! up "$daemon" && ok "IDLE: the daemon reparented to systemd is stopped" || bad "daemon still runs: $(cat "$TMP/out.idle")"
up "$lead" && up "$mcp" && up "$helper" && ok "IDLE: the agent and its tool server (and the server's helper) stay" || bad "idle took the agent: $(cat "$TMP/out.idle")"

# ENDED: an orphan that left the cgroup and its parent (only its environment names the worker), then the lead goes
YMIR_CEILING_SCOPE="$u1.scope" setsid -f bash -c "echo \$\$ > $TMP/w1.stray; exec sleep 914" </dev/null >/dev/null 2>&1
wait_for '[ -s "$TMP/w1.stray" ]'; stray="$(cat "$TMP/w1.stray")"; MINE+=("$stray")
case "$(cg "$stray")" in */"$u1.scope") bad "the orphan should stand outside the worker's scope" ;; *) ok "an orphan outside the worker's scope, linked only by its environment" ;; esac
# and a browser that cleared its environment, left its parent and its cgroup, but kept the worker's worktree as its cwd
(cd "$TMP/wt" && env -i setsid -f "$TMP/chrome-headless-shell" 932 </dev/null >/dev/null 2>&1)
wait_for '[ -n "$(pgrep -f "^$TMP/chrome-headless-shell 932")" ]'; lost="$(pgrep -f "^$TMP/chrome-headless-shell 932")"; MINE+=("$lost")
kill -9 "$lead"; wait "$lead" 2>/dev/null  # kill: end the test lead abruptly
python3 "$E" scopes reap --agents "$TMP/agents.json" --grace 1 >"$TMP/out.ended"
wait_for '! up "$srv" && ! up "$stray" && ! up "$lost"'
! up "$lost" && ok "ENDED: a browser that left the cgroup, its parent and its environment is found by the worktree" || bad "lost browser still runs: $(cat "$TMP/out.ended")"
up "$older" && ok "a browser in the same worktree that started BEFORE the worker is left alone" || bad "the older browser was stopped"
! up "$srv" && ! up "$stray" && ! up "$helper" && grep -q '"ended"' "$TMP/out.ended" && ok "ENDED: everything left in the scope, and the orphan that left it, is stopped" \
  || bad "ended: $(cat "$TMP/out.ended")"
wait_for '! systemctl --user is-active -q "$u1.scope"'
python3 "$E" scopes reap >/dev/null
[ ! -e "$TMP/records/$u1.scope" ] && ok "the empty scope's record is removed" || bad "record left: $(ls "$TMP/records")"

# the worktree link takes only a LINKED worktree (#1140 judge, round 1): a worker whose record names a primary
# checkout (a .git directory) ends, and an orphan browser of the operator's started there after it is left alone
mkdir -p "$TMP/repo/.git"
ur="ymir-test-repo-$$"
"$S" --errand "r-$$" --cwd "$TMP/repo" --name "$ur" -- sleep 918 >/dev/null 2>&1 & r=$!
MINE+=("$r")
wait_for '[ -s "$TMP/records/$ur.scope" ]' && wait_for 'case "$(cg "$r")" in */"$ur.scope") true ;; *) false ;; esac'
CGS+=("$(cg "$r")")
sleep 1.2
(cd "$TMP/repo" && env -i setsid -f "$TMP/chrome-headless-shell" 933 </dev/null >/dev/null 2>&1)
wait_for '[ -n "$(pgrep -f "^$TMP/chrome-headless-shell 933")" ]'; shared="$(pgrep -f "^$TMP/chrome-headless-shell 933")"; MINE+=("$shared")
kill -9 "$r"; wait "$r" 2>/dev/null  # kill: end the test recorder abruptly
python3 "$E" scopes reap --grace 1 >"$TMP/out.repo"
sleep 0.5
up "$shared" && ok "ENDED: a browser in a primary checkout (a .git directory) is not linked to the worker" \
  || bad "the shared checkout's browser was stopped: $(cat "$TMP/out.repo")"
kill "$shared" 2>/dev/null

# `scopes stop <errand>`: the seat closed — that errand's scope only
u2="ymir-test-a-$$"; u3="ymir-test-b-$$"
"$S" --errand "a-$$" --name "$u2" -- sleep 915 >/dev/null 2>&1 & a=$!
"$S" --errand "b-$$" --name "$u3" -- sleep 916 >/dev/null 2>&1 & b=$!
MINE+=("$a" "$b")
wait_for '[ -s "$TMP/records/$u2.scope" ] && [ -s "$TMP/records/$u3.scope" ]'
wait_for 'case "$(cg "$a")$(cg "$b")" in *"$u2.scope"*"$u3.scope") true ;; *) false ;; esac'
CGS+=("$(cg "$a")" "$(cg "$b")")
python3 "$E" scopes stop "a-$$" --grace 1 >/dev/null
wait_for '! up "$a"'
! up "$a" && up "$b" && ok "scopes stop <errand> empties that errand's scope and no other" || bad "stop: a=$(up "$a" && echo up) b=$(up "$b" && echo up)"
kill "$b" 2>/dev/null

# adopt: a running process and its child go into a new ceiling scope
bash -c 'sleep 917 & wait' </dev/null >/dev/null 2>&1 & p=$!; MINE+=("$p")
wait_for '[ -n "$(python3 "$E" tree "$p" | sed -n 2p)" ]'
kid="$(python3 "$E" tree "$p" | sed -n 2p)"; MINE+=("$kid")
u4="ymir-test-adopt-$$"
"$S" adopt --ceiling --errand "c-$$" --name "$u4" "$p" >/dev/null 2>&1
wait_for 'case "$(cg "$p")" in */"$u4.scope") true ;; *) false ;; esac'   # the user manager moves them as a job
CGS+=("$(cg "$p")")
[ "$(cg "$p")" = "$(cg "$kid")" ] && case "$(cg "$p")" in */"$u4.scope") true ;; *) false ;; esac \
  && ok "adopt: the process and its child stand in the new scope" || bad "adopt: $(cg "$p") / $(cg "$kid")"
systemctl --user show -p CPUWeight "$u4.scope" | grep -q '^CPUWeight=20$' && ok "adopt: the scope carries the ceiling" || bad "adopt props"
[ "$(cut -d' ' -f19 "/proc/$kid/stat")" -ge 15 ] 2>/dev/null && ok "adopt: the adopted processes are reniced" || bad "adopt nice: $(cut -d' ' -f19 "/proc/$kid/stat")"
kill "$kid" "$p" 2>/dev/null

[ "$fail" = 0 ] && printf 'PASS  test_worker_scope_reap\n' || printf 'FAIL  test_worker_scope_reap\n'
exit "$fail"
