#!/usr/bin/env bash
# test_github_reach.sh — the house rides out a GitHub address that does not answer (2026-12-13).
#
# Stand-in gh, git, curl and systemctl, each driven by a plan file: one line per call, `net` (a timeout), `auth` (a
# refusal) or `ok`. A fenced home, a fenced state dir and a fenced unit dir; nothing touches the real home or systemd.
#
#   1. the helper: a network error then success passes; a network error every time returns 75; an auth refusal is
#      returned at once, never tried again, and is not 75; the stamp keeps the streak and a success clears it
#   2. the warden doors: GitHub silent → exit 75 with one plain line; a timeout then an answer → allowed through;
#      a refusal → exit 3, as before; issue-watch's issue list and review-watch's `gh auth status` (the call
#      after the identity gate) ride out a timeout the same way → exit 75, a refusal keeps its old exit
#   3. the home's clock: a fetch that never answers → exit 75; a fetch that answers on the second try → exit 0
#   4. the SSH-keys ward: GitHub silent → exit 75, the keys on disk kept; a timeout then the keys → exit 0;
#      a 404 → exit 1
#   5. the units: the five warden doors, the home's clock and the SSH-keys ward all count 75 as success
#   6. the trouble panel's github row: RED only after an hour of unanswered calls
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
LIB="$ROOT/bin/forge/github-reach-lib.sh"
PASS=0; FAIL=0
t() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL: %s\n' "$name"; fi; }
T="$(mktemp -d "${TMPDIR:-/tmp}/github-reach-test.XXXXXX")"; trap 'rm -rf "$T"' EXIT
REALGIT="$(command -v git)"
FAKE="$T/bin"; mkdir -p "$FAKE"
export GITHUB_REACH_BACKOFF=0 GITHUB_REACH_TRIES=4 GITHUB_REACH_STAMP="$T/stamp.json"
export YMIR_STATE_DIR="$T/state" HOME="$T/userhome" XDG_CONFIG_HOME="$T/cfg"
mkdir -p "$YMIR_STATE_DIR" "$HOME" "$XDG_CONFIG_HOME"

# next <tool> — pop the first line of <tool>.plan (an empty plan answers ok) and count the call
cat >"$T/next.sh" <<X
tool="\$1"; plan="$T/\$tool.plan"; echo x >>"$T/\$tool.calls"
step="\$(head -n1 "\$plan" 2>/dev/null)"; [ -n "\$step" ] || step=ok
tail -n +2 "\$plan" >"\$plan.n" 2>/dev/null; mv -f "\$plan.n" "\$plan" 2>/dev/null
printf '%s' "\$step"
X
cat >"$FAKE/gh" <<X
#!/usr/bin/env bash
case "\$(bash "$T/next.sh" gh)" in
  net)  printf 'error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com\n' >&2; exit 1 ;;
  auth) printf 'HTTP 401: Bad credentials (https://api.github.com/user)\n' >&2; exit 1 ;;
  *)    case "\$*" in *"pr list"*) printf '[]\n' ;; *) printf 'octo\n' ;; esac ;;
esac
X
cat >"$FAKE/curl" <<X
#!/usr/bin/env bash
case "\$(bash "$T/next.sh" curl)" in
  net)  printf 'curl: (28) Connection timed out after 15001 milliseconds\n' >&2; exit 28 ;;
  404)  printf 'curl: (22) The requested URL returned error: 404\n' >&2; exit 22 ;;
  *)    cat "$T/key.pub" ;;
esac
X
cat >"$FAKE/git" <<X
#!/usr/bin/env bash
for a in "\$@"; do
  if [ "\$a" = fetch ]; then
    if [ "\$(bash "$T/next.sh" git)" = net ]; then
      printf "fatal: unable to access 'https://github.com/octo/home.git/': Failed to connect to github.com port 443 after 130001 ms: Connection timed out\n" >&2
      exit 128
    fi
    break
  fi
done
exec "$REALGIT" "\$@"
X
printf '#!/usr/bin/env bash\nexit 0\n' >"$FAKE/systemctl"
chmod +x "$FAKE"/*
export PATH="$FAKE:$PATH"
plan() { local tool="$1"; shift; printf '%s\n' "$@" >"$T/$tool.plan"; : >"$T/$tool.calls"; }
calls() { grep -c . "$T/$1.calls" 2>/dev/null || echo 0; }
stamp_first() { sed -n 's/.*"first_fail": *\([0-9]*\).*/\1/p' "$GITHUB_REACH_STAMP" 2>/dev/null; }

# ── 1 · the helper ──────────────────────────────────────────────────────────────────────────────────
plan gh net ok
out="$(bash -c '. "$1"; github_call gh api user' _ "$LIB" 2>/dev/null)"; rc=$?
t "helper: a timeout then an answer passes (rc 0)" test "$rc" = 0
t "helper: the answer of the second try is what the caller reads" test "$out" = octo
t "helper: the call was tried twice" test "$(calls gh)" = 2
t "helper: a success stamps no streak" test "$(stamp_first)" = 0

plan gh net net net net net
bash -c '. "$1"; github_call gh api user' _ "$LIB" >/dev/null 2>&1; rc=$?
t "helper: a timeout on every try returns 75" test "$rc" = 75
t "helper: it tried GITHUB_REACH_TRIES (4) times, no more" test "$(calls gh)" = 4
first="$(stamp_first)"
t "helper: the stamp keeps when the streak began" test "${first:-0}" -gt 0
# a second unanswered pass keeps the streak's start; a success clears it
printf '{"first_fail": 1000, "last_fail": 1000, "fails": 3, "last_ok": 0, "what": "gh"}\n' >"$GITHUB_REACH_STAMP"
plan gh net net net net
bash -c '. "$1"; github_call gh api user' _ "$LIB" >/dev/null 2>&1
t "helper: a later unanswered pass keeps the streak's first failure, and counts it" \
  bash -c 'test "$1" = 1000 && grep -q "\"fails\": 4" "$2"' _ "$(stamp_first)" "$GITHUB_REACH_STAMP"
plan gh ok
bash -c '. "$1"; github_call gh api user' _ "$LIB" >/dev/null 2>&1
t "helper: one answer clears the streak" test "$(stamp_first)" = 0

# a timeout, then a refusal: the timeout is tried again, the refusal ends it there (two calls, never the third)
plan gh net auth ok
err="$(bash -c '. "$1"; github_call gh api user' _ "$LIB" 2>&1 >/dev/null)"; rc=$?
t "helper: an auth refusal fails non-zero, and not 75" bash -c 'test "$1" -ne 0 && test "$1" -ne 75 && test "$2" = 2' _ "$rc" "$(calls gh)"
t "helper: an auth refusal is never tried again" test "$(calls gh)" = 2
t "helper: the refusal's own words reach the caller" grep -q "Bad credentials" <<<"$err"

# ── 2 · the warden doors ────────────────────────────────────────────────────────────────────────────
H="$T/home"; mkdir -p "$H/hodd/identity" "$H/hodd/data" "$H/state"
cat >"$H/hodd/identity/projects.yaml" <<'YAML'
projects:
- id: ours
  git: { host: github.com, owner: octo, repo: ours, remote: origin, default_branch: main, auth: gh }
YAML
printf '{"heart": "heartbox", "hosts": {"heimdall": {"roles": ["dev"]}, "heartbox": {"roles": ["heart"]}}}\n' >"$H/hodd/data/fleet.json"
door() {  # the identity gate exactly as a warden door runs it
  YMIR_HOME="$H" YMIR_MACHINE=heimdall bash -c '. "$1"; warden_begin pr-watch; warden_require_identity || warden_refused $?; echo through' \
    _ "$ROOT/bin/forge/warden-lib.sh"
}
plan gh net net net net
out="$(door 2>&1)"; rc=$?
t "warden: GitHub silent → the door exits 75" test "$rc" = 75
t "warden: with one plain line" grep -q "pr-watch: GitHub did not answer on heimdall — skipped this pass" <<<"$out"
t "warden: and not the old refusal" bash -c '! grep -q "no GitHub identity answers" <<<"$1"' _ "$out"
plan gh net net ok
out="$(door 2>/dev/null)"; rc=$?
t "warden: two timeouts then an answer goes through, on the third try" \
  bash -c 'test "$1" = 0 && test "$2" = through && test "$3" = 3' _ "$rc" "$out" "$(calls gh)"
plan gh auth
door >/dev/null 2>&1; rc=$?
t "warden: an auth refusal still ends 3" test "$rc" = 3

# the door's NEXT GitHub call rides out a timeout too, not only the identity gate (#1136 judge, round 1):
# the real doors run, the identity answers, and the call after it never does → exit 75, one plain line.
mkdir -p "$H/config/machines/heimdall"
printf 'issue-watch:\n  enabled: on\nreview-watch:\n  enabled: on\n' >"$H/config/machines/heimdall/wardens.yaml"
realdoor() {  # <door script> <args…>
  local d="$1"; shift
  YMIR_HOME="$H" YMIR_MACHINE=heimdall YMIR_STATE_DIR="$H/state" ISSUE_WATCH_REPO=octo/ours \
    bash "$ROOT/bin/forge/$d" "$@"
}
plan gh ok net net net net
out="$(realdoor issue-watch.sh --dry-run 2>&1)"; rc=$?
t "issue-watch: identity answers, the issue list never does → exit 75" test "$rc" = 75
t "issue-watch: with one plain line" grep -q "issue-watch: GitHub did not answer — skipped this pass" <<<"$out"
t "issue-watch: the list was tried GITHUB_REACH_TRIES (4) times after the identity" test "$(calls gh)" = 5
plan gh ok auth
realdoor issue-watch.sh --dry-run >/dev/null 2>&1; rc=$?
t "issue-watch: a refused issue list still ends 1" test "$rc" = 1
plan gh ok net net net net
out="$(realdoor review-watch.sh --repo octo/ours --dry-run 2>&1)"; rc=$?
t "review-watch: identity answers, gh auth status never does → exit 75" test "$rc" = 75
t "review-watch: with one plain line" grep -q "review-watch: GitHub did not answer — skipped this pass" <<<"$out"
plan gh ok auth
out="$(realdoor review-watch.sh --repo octo/ours --dry-run 2>&1)"; rc=$?
t "review-watch: a refused gh auth status still ends 3, with the refusal" \
  bash -c 'test "$1" = 3 && grep -q "NO working GitHub identity" <<<"$2"' _ "$rc" "$out"

# ── 3 · the home's clock ────────────────────────────────────────────────────────────────────────────
G="$T/origin.git"; HM="$T/ymirhome"
"$REALGIT" init -q --bare -b main "$G"
"$REALGIT" init -q -b main "$HM"
"$REALGIT" -C "$HM" -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
"$REALGIT" -C "$HM" remote add origin "$G"
"$REALGIT" -C "$HM" push -q origin main 2>/dev/null
"$REALGIT" -C "$HM" fetch -q origin
clock() { YMIR_HOME="$HM" bash "$ROOT/bin/vault/home-sync-clock.sh"; }
plan git net net net net
out="$(clock 2>&1)"; rc=$?
t "clock: a fetch GitHub never answers → exit 75" test "$rc" = 75
t "clock: with one plain line" grep -q "home-sync-clock: GitHub did not answer — skipped this pass" <<<"$out"
plan git net ok
out="$(clock 2>&1)"; rc=$?
t "clock: a fetch that answers on the second try → exit 0" test "$rc" = 0
t "clock: and it reports its pass" grep -q "home-sync-clock,pulled=0" <<<"$out"

# ── 4 · the SSH-keys ward ───────────────────────────────────────────────────────────────────────────
ssh-keygen -q -t ed25519 -N '' -C test -f "$T/key" >/dev/null
AK="$T/authorized_keys"; printf '%s kept\n' "$(cut -d' ' -f1,2 "$T/key.pub")" >"$AK"; cp "$AK" "$T/ak.before"
keys() { HEIMDALL_KEYS_FILE="$AK" bash "$ROOT/bin/host/heimdall-ssh-keys.sh" add octo --quiet; }
plan curl net net net net
out="$(keys 2>&1)"; rc=$?
t "ssh-keys: GitHub silent → exit 75" test "$rc" = 75
t "ssh-keys: with one plain line" grep -q "heimdall: GitHub did not answer — skipped this pass" <<<"$out"
t "ssh-keys: GitHub silent → 75, and the keys on disk are kept" bash -c 'test "$1" = 75 && cmp -s "$2" "$3"' _ "$rc" "$AK" "$T/ak.before"
plan curl net ok
keys >/dev/null 2>&1; rc=$?
t "ssh-keys: a timeout then the keys → exit 0" test "$rc" = 0
# a timeout, then a 404: the timeout is tried again, the 404 is GitHub's own answer and ends it (two calls)
plan curl net 404 ok
keys >/dev/null 2>&1; rc=$?
t "ssh-keys: an unknown user (404) is still a failure, 1" bash -c 'test "$1" = 1 && test "$2" = 2' _ "$rc" "$(calls curl)"
t "ssh-keys: a 404 is never tried again" test "$(calls curl)" = 2

# ── 5 · the units count 75 as success ───────────────────────────────────────────────────────────────
for d in pr-watch review-seat issue-watch ship-watch review-watch; do
  svc="$(python3 - "$ROOT" "$d" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]) / "bin/engine"))
import units, yaml
doc = yaml.safe_load(open(Path(sys.argv[1]) / "config/units.yaml"))
e = next(x for x in doc["units"] if x["name"] == sys.argv[2])
print(units.render_entry(e, Path("/pin"), {})[sys.argv[2] + ".service"])
PY
)"
  t "units: $d counts 75 as success, and still 78" bash -c 'grep -qx "SuccessExitStatus=75" <<<"$1" && grep -qx "SuccessExitStatus=78" <<<"$1"' _ "$svc"
done
YMIR_HOME="$HM" bash "$ROOT/bin/vault/home-sync-clock.sh" --install-timer >/dev/null 2>&1
t "units: the home's clock (its own writer) counts 75 as success" grep -qx "SuccessExitStatus=75" "$XDG_CONFIG_HOME/systemd/user/home-sync-clock.service"
HEIMDALL_UNIT_DIR="$T/units" bash "$ROOT/bin/host/heimdall-ssh-keys.sh" timer install >/dev/null 2>&1
t "units: the SSH-keys ward (its own writer) counts 75 as success" grep -qx "SuccessExitStatus=75" "$T/units/heimdall-ssh-keys.service"

# ── 6 · the trouble row ─────────────────────────────────────────────────────────────────────────────
TS="$T/tstate"; mkdir -p "$TS"
row() { YMIR_HOME="$H" YMIR_STATE_DIR="$TS" TROUBLE_HOST=testhost bash "$ROOT/bin/ward/trouble.sh" read --json --only github 2>/dev/null \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["rows"][0]["state"])' 2>/dev/null; }
t "trouble: no stamp yet is a SKIP, never a red" test "$(row)" = SKIP
now="$(date +%s)"
printf '{"first_fail": %s, "last_fail": %s, "fails": 2, "last_ok": 0, "what": "gh"}\n' "$((now - 600))" "$now" >"$TS/github-reach.json"
t "trouble: ten minutes of unanswered calls is not trouble yet" test "$(row)" = ok
printf '{"first_fail": %s, "last_fail": %s, "fails": 12, "last_ok": 0, "what": "git"}\n' "$((now - 3700))" "$now" >"$TS/github-reach.json"
t "trouble: past the hour it is RED" test "$(row)" = RED
printf '{"first_fail": 0, "last_fail": 0, "fails": 0, "last_ok": %s, "what": "gh"}\n' "$now" >"$TS/github-reach.json"
t "trouble: an answer clears it" test "$(row)" = ok

printf 'test_github_reach: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
