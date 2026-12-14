#!/usr/bin/env bash
# seat-report.sh — one read-only report of this seat, as JSON (plan 334, phase A).
#
# card:
#   id: seat-report
#   does: print this seat's pin drift, cron rows, wake queue, live errands and unpushed branches as JSON
#   when: a hall or a fleet page asks what a seat is doing; is this seat behind, stuck or holding work
#   run: bin/fleet/seat-report.sh --json
#   effect: read, network
#   test: bin/fleet/tests/test_seat_report.sh
#   reason: every panel read its own collector; this is the one door, fit for a forced read-only ssh key
# end card
#
# Takes no other argument (it is the only command such a key may run). Each field carries measured_at; one that
# cannot be measured says "unknown", never 0. No address, mail, URL or path leaves. YMIR_OFFLINE=1 skips the fetch.
set -u
case "${1-}" in --json|'') ;; -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) printf 'seat-report: it takes --json only\n' >&2; exit 2 ;; esac
ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
h="${YMIR_HOME:-}"; [ -n "$h" ] || ymir_home_root h 2>/dev/null || h=""
repo="${SEAT_REPORT_REPO:-}"
[ -n "$repo" ] || repo="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##')"
exec python3 -I - "${repo:-$ROOT}" "${SEAT_REPORT_PIN:-${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}}" \
  "${SEAT_REPORT_STATE:-${h:+$h/state}}" "${SEAT_REPORT_CRON:-${h:+$h/config/cron.yaml}}" "${SEAT_REPORT_HERDR:-herdr}" <<'PY'
import json, os, re, subprocess, sys, time

repo, pin, state, cron, herdr = sys.argv[1:6]
U = "unknown"
stamp = lambda: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())

def run(args, timeout=10):
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL,
                           env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
    except (OSError, subprocess.SubprocessError):
        return None
    return p.stdout.strip() if p.returncode == 0 else None

def scrub(text):
    text = re.sub(r"\b[a-z]+://\S+|\S+@\S+\.\w+|(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?|~?/[\w.\-]+(?:/[\w.\-]+)+", "…", text)
    return text[:160]

def pin_report():
    fetched = os.environ.get("YMIR_OFFLINE") != "1" and run(["git", "-C", repo, "fetch", "-q", "origin", "main"]) is not None
    head = run(["git", "-C", pin, "rev-parse", "HEAD"]) if os.path.isdir(pin) else None
    if head is None and os.path.isdir(pin):  # a built release is not a git tree: its directory name is the sha
        name = os.path.basename(os.path.realpath(pin))
        head = run(["git", "-C", repo, "rev-parse", "-q", "--verify", name + "^{commit}"])
    behind = run(["git", "-C", repo, "rev-list", "--count", f"{head}..origin/main"]) if head else None
    return {"sha": head[:12] if head else U, "behind": int(behind) if behind is not None else U,
            "fetched": bool(fetched), "measured_at": stamp()}

def cron_report():
    try:
        rows = [l.split() for l in open(cron) if l.strip() and not l.lstrip().startswith("#")]
    except OSError:
        return {"jobs": U, "invalid": U, "measured_at": stamp()}
    at = re.compile(r"^(@hourly(:[0-5]?\d)?|@daily|@every:([1-9]|[1-5]\d)|([01]\d|2[0-3]):[0-5]\d)$")
    day = re.compile(r"^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)(day|sday|nesday|rsday|urday)?(,.*)?$")

    def readable(words):  # as Nornir reads a row: role and day gates may stand before the time
        return any(at.match(w) for w in words[:next((n + 1 for n, w in enumerate(words)
                   if not (w.startswith("@") and not at.match(w)) and not day.match(w)), 0)])
    return {"jobs": len(rows), "invalid": sum(1 for r in rows if not readable(r)), "measured_at": stamp()}

def wake_report():
    if not state or not os.path.isdir(state):
        return {"length": U, "oldest_age_s": U, "oldest": U, "measured_at": stamp()}
    try:
        rows = [l.rstrip("\n").split("\t", 4) for l in open(os.path.join(state, ".wake-queue"), errors="replace") if re.match(r"\d+\t", l)]  # an entry may run over lines
    except FileNotFoundError:
        rows = []
    except OSError:
        return {"length": U, "oldest_age_s": U, "oldest": U, "measured_at": stamp()}
    age, line = U if rows else 0, ""
    if rows and rows[0][0].isdigit():
        age = max(0, int(time.time()) - int(rows[0][0]))
        line = scrub(rows[0][4] if len(rows[0]) > 4 else "")
    return {"length": len(rows), "oldest_age_s": age, "oldest": line, "measured_at": stamp()}

def errand_report():
    out = run([herdr, "agent", "list"])
    try:
        agents = json.loads(out)["result"]["agents"]
    except (TypeError, ValueError, KeyError):
        return {"live": U, "rows": [], "measured_at": stamp()}
    rows = [{"name": os.path.basename(a.get("cwd") or "") or U, "agent": a.get("agent", U),
             "status": a.get("agent_status", U)} for a in agents]
    return {"live": len(rows), "rows": rows, "measured_at": stamp()}

def unpushed_report():
    names = run(["git", "-C", repo, "for-each-ref", "--format=%(refname:short)", "refs/heads"])
    if names is None:
        return {"branches": U, "count": U, "measured_at": stamp()}
    held = [b for b in names.split("\n") if b and (run(["git", "-C", repo, "rev-list", "--count", b, "--not", "--remotes"]) or "0") != "0"]
    return {"branches": held[:50], "count": len(held), "measured_at": stamp()}

print(json.dumps({"pin": pin_report(), "cron": cron_report(), "wakes": wake_report(),
                  "errands": errand_report(), "unpushed": unpushed_report()}, ensure_ascii=False))
PY
