#!/usr/bin/env bash
# pr-watch.sh — TELL HIM a PR arrived. A watcher that only queues a wake tells nobody.
#
# WHY (the Allfather, 2026-11-11, at 01:00): *"WHY DONT WE GET TO KNOW FROM THE GITHUB THAT PRS ARE
# THERE?? DONT WE HAVE ANY FUNCING WATCHERS?"* We had one — `review-watch` — and it raised an ask into
# the arm's queue. An ask is not a notification: it waits for a drain, and the drain happens when the
# arm wakes for another reason. So a PR could sit for eight hours and the operator never heard the door.
#
# This door speaks on the channel he actually reads, and it stays quiet otherwise:
#   new PR            → one line: number · author · title · CI state
#   still open > 1h   → one line per PR per HOUR (not per minute)
#   merged / closed   → one line, then forgotten
#   nothing changed   → silence (a chatty watcher is ignored, which is worse than none)
#
# Usage: pr-watch.sh [--dry-run] [--hours N] [--status]
# Exit: 0 ran · 1 a fault (named) · 2 usage · 3 refused · 75 GitHub did not answer (skipped this pass) · 78 not seated here.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'pr-watch.sh — TELL HIM a PR arrived.'; exit 0 ;; esac; fi
set -uo pipefail
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"
STATE=""; hoard_state_dir STATE; mkdir -p "$STATE"
SEEN="$STATE/pr-watch.json"; REPO="${PR_WATCH_REPO:-zerwiz/ymir}"
DRY=0; HOURS=1; STATUS=0
ORIG=("$@")
while [ $# -gt 0 ]; do case "$1" in --dry-run) DRY=1; shift;; --hours) HOURS="${2:-1}"; shift 2;; --status) STATUS=1; shift;; *) shift;; esac; done
# plan 290 §3 — the shared law every outward door keeps (bin/forge/warden-lib.sh): this machine must
# NAME the door, the repository must be the operator's, and the hand must be the identity it names.
. "$ROOT/bin/forge/warden-lib.sh"
warden_begin pr-watch || exit 1
# ── the clock ──────────────────────────────────────────────────────────────────────────────────
# A watcher nobody starts is a watcher that never speaks. `--install-timer` seats a user unit that
# runs this door every 5 minutes, so a PR is announced within minutes of arriving, with or without
# anyone remembering to look.
for _a in "${ORIG[@]}"; do [ "$_a" = "--install-timer" ] && TIMER=1; done
if [ "${TIMER:-0}" = 1 ]; then
  # plan 290 rule 1: seating is the operator's decision for THIS machine, not the door's.
  warden_seat_allowed pr-watch || exit 3
  U="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"; mkdir -p "$U"
  # the unit is the register's (config/units.yaml: pr-watch) and the one writer renders it against the
  # PINNED runtime, never the tree this door ran from (plan 269)
  bash "$ROOT/bin/engine/units.sh" write pr-watch --no-restart >/dev/null || { printf 'pr: units.sh could not write the unit\n' >&2; exit 1; }
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user enable --now pr-watch.timer >/dev/null 2>&1 || true
  printf 'pr-watch-timer[2]{unit,state}:\n  "%s","%s"\n' "$U/pr-watch.timer" "$(systemctl --user is-active pr-watch.timer 2>/dev/null)"
  exit 0
fi

command -v gh >/dev/null 2>&1 || { printf 'pr-watch: gh missing\n' >&2; exit 1; }
# 2 · own repositories only · 3 · the machine's own identity (plan 290)
WARDEN_REPOS="$REPO"
warden_require_door || exit "${WARDEN_RC_NOT_HERE:-78}"
warden_require_repos "$REPO" || exit 3
warden_require_identity || warden_refused $?
NOW=$(date +%s)
prs=$(github_call gh pr list --repo "$REPO" --state open --json number,title,author,mergeStateStatus,createdAt,headRefName 2>/dev/null); rc=$?
[ "$rc" = "$GITHUB_RC_TEMPFAIL" ] && github_tempfail pr-watch
[ "$rc" = 0 ] || { printf 'pr-watch: gh pr list failed for %s\n' "$REPO" >&2; exit 1; }
[ -n "$prs" ] || prs='[]'
SAID="$(python3 - "$SEEN" "$NOW" "$HOURS" "$DRY" "$STATUS" "$REPO" "$ROOT" <<PY
import json,sys,os,re,subprocess,datetime,hashlib
seen_path,now,hours,dry,status,repo,root = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]=='1', sys.argv[5]=='1', sys.argv[6], sys.argv[7]
prs = json.loads('''$prs''')
seen = {}
if os.path.exists(seen_path):
    try: seen = json.load(open(seen_path))
    except Exception: seen = {}
out = []
for p in prs:
    n = str(p['number']); created = int(datetime.datetime.strptime(p['createdAt'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=datetime.timezone.utc).timestamp())
    age_h = (now - created) / 3600
    s = seen.get(n, {})
    ci = 'green' if p['mergeStateStatus'] in ('CLEAN','UNSTABLE') else p['mergeStateStatus'].lower()
    if not s.get('announced'):
        out.append(f"new PR #{n} by {p['author']['login']}: {p['title'][:80]} — CI {ci}, open {age_h:.0f}h")
        s['announced'] = True
    elif age_h >= hours:
        last = s.get('last_nag', 0)
        if now - last >= 3600:
            out.append(f"PR #{n} still open after {age_h:.0f}h: {p['title'][:70]} — CI {ci}")
            s['last_nag'] = now
    s['title'] = p['title']; seen[n] = s
for n in list(seen):
    if n not in {str(p['number']) for p in prs}:
        out.append(f"PR #{n} left the queue (merged or closed): {seen.pop(n).get('title','')[:70]}")
if status:
    print(f"pr-watch[1]{{repo,open,would_say}}:\n  \"{repo}\",\"{len(prs)}\",\"{len(out)}\"")
delivered = True
if out and not dry and prs:
    body = "\n".join("• " + l for l in out)
    first = body.split('\n')[0][:180]
    # ONE NOTICE PER PR PER DAY (2026-11-15). The key was a hash of the whole body, and the body carries the age —
    # "after 7h", "after 8h" — so every run produced a new key and the operator was told the same thing hourly. A
    # notice is keyed by the PR and the DAY; the message still carries the age, so the second notice of a day says
    # nothing unless the PR itself moved (a new number, or a new day).
    r = subprocess.run([os.path.join(root,'bin/notify/send.sh'),
                        '--source','engine','--severity','HIGH','--message',first,
                        '--family','pr-watch','--key','pr-watch-'+hashlib.sha1(('|'.join(sorted(re.findall(r'PR #(\\d+)', body)))+'|'+__import__('datetime').date.today().isoformat()).encode()).hexdigest()[:12],'--target','pr:%s' % prs[0]['number']], check=False)
    delivered = (r.returncode == 0)
# RULES/49: a write is not a delivery. A line is recorded as announced only when the send RETURNED 0;
# otherwise it is announced again next pass, because a message that never arrived must not be remembered
# as sent. (The first version of this door marked three PRs as announced while the sender was failing.)
if not delivered:
    seen = {k: {kk: vv for kk, vv in v.items() if kk != 'announced'} for k, v in seen.items()}
json.dump(seen, open(seen_path,'w'), indent=1)
print("\n".join(out) if out else "pr-watch: nothing new (silence is the healthy signal)")
PY
)"
printf '%s\n' "$SAID"
# 4 · every outward act is a Rune: machine, door, identity, repository, and what it rested on.
case "$SAID" in
  ""|"pr-watch: nothing new"*) if [ "$STATUS" = 1 ]; then
      warden_runes pass "read $REPO; nothing to say this pass" >/dev/null ; fi ;;
  *) if [ "$DRY" = 1 ]; then
       warden_runes dry-run "would tell the operator $(printf '%s' "$SAID" | grep -c . ) line(s) about $REPO"
     else
       warden_runes told "told the operator $(printf '%s' "$SAID" | grep -c . ) line(s) about $REPO"
     fi ;;
esac
