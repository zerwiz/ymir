#!/usr/bin/env bash
# test_hook_detach.sh — a Claude Code hook never keeps the session's output open (fault found 2026-12-04).
# A fake parent runs each hook with stdout and stderr on pipes, reads to end-of-file, and measures how long after
# the hook RETURNED the end-of-file arrived. A slow fake door (sleeps, keeps what it inherits) stands in for the real one.
set -u
ROOT="$(dirname "${BASH_SOURCE[0]}")/../../.."; ROOT="$(readlink -f "$ROOT")"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_STATE_HOME="$T/home/.local/state"; mkdir -p "$HOME"
unset YMIR_STATE_DIR

# eof_lag <hook> <stdin-text> → "<seconds the hook took> <seconds from hook return to EOF>"
eof_lag() {
  python3 -I - "$1" "$2" <<'PY'
import subprocess, sys, threading, time
p = subprocess.Popen(["bash", sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
p.stdin.write(sys.argv[2].encode()); p.stdin.close()
eof = {}
def drain(f, k):
    f.read(); eof[k] = time.time()
ts = [threading.Thread(target=drain, args=(p.stdout, "o")), threading.Thread(target=drain, args=(p.stderr, "e"))]
t0 = time.time()
[t.start() for t in ts]
p.wait(); ret = time.time()
[t.join() for t in ts]
print(f"{ret - t0:.2f} {max(eof.values()) - ret:.2f}")
PY
}
under() { awk -v v="$1" -v m="$2" 'BEGIN{exit !(v<m)}'; }

# ── reply-back: the slow door sleeps 6 s and keeps the descriptors it was given ───────────────
FAKE="$T/runtime"; mkdir -p "$FAKE/bin/agents"
cat >"$FAKE/bin/agents/reply.sh" <<'S'
#!/usr/bin/env bash
cat >"$HOME/payload.seen"
sleep 6
S
export YMIR_ROOT="$FAKE"
read -r took lag < <(eof_lag "$ROOT/.claude/hooks/reply-back.sh" '{"transcript_path":"x"}')
under "$took" 2 && good "reply-back returns at once (${took}s)" || bad "reply-back is slow" "$took s"
under "$lag" 2 && good "reply-back: end-of-file arrives within 2 s of the hook's return (${lag}s)" || bad "reply-back holds the output open" "$lag s"
sleep 1
[ "$(cat "$HOME/payload.seen" 2>/dev/null)" = '{"transcript_path":"x"}' ] && good "the door still receives the payload" || bad "payload lost" "$(cat "$HOME/payload.seen" 2>&1)"

# ── saga-session: a stage leaves a child holding the descriptors ──────────────────────────────
FAKE2="$T/home2"; mkdir -p "$FAKE2/.pi" "$FAKE2/RULES" "$FAKE2/bin/time"
cat >"$FAKE2/bin/time/saga-sessionstart-run.sh" <<'S'
#!/usr/bin/env bash
echo "digest line"
( sleep 6 ) &
S
chmod +x "$FAKE2/bin/time/saga-sessionstart-run.sh"
export BROKK_ROOT_OVERRIDE="$FAKE2"
read -r took lag < <(eof_lag "$ROOT/.claude/hooks/saga-session.sh" '{"source":"startup"}')
under "$lag" 2 && good "saga-session: end-of-file arrives within 2 s of the hook's return (${lag}s)" || bad "saga-session holds the output open" "$lag s"
out="$(printf '{"source":"startup"}' | bash "$ROOT/.claude/hooks/saga-session.sh" 2>&1)"
[ "$out" = "digest line" ] && good "saga-session still prints the digest" || bad "digest lost" "$out"
unset BROKK_ROOT_OVERRIDE

printf '\n%d ok, %d failed\n' "$ok" "$fail"; [ "$fail" = 0 ]
