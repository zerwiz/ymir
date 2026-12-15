#!/usr/bin/env bash
# issue-watch.sh — READ THE ISSUES, and close the ones that are already solved.
#
# WHY (the Allfather, 2026-11-11): *"are nobody reading the issues and solving them?"* He was right:
# `pr-watch` watched pull requests and nothing at all watched issues, so the house's own red-main issue
# (#657) sat unread while every gate it named was being fixed by hand in another window.
#
# What this door does, every five minutes:
#   a NEW issue              → one line to the operator: number · title · labels · age
#   an issue labelled main-red → if `bin/gates/ci-verify.sh` is GREEN, comment why and CLOSE it
#                                (that is not a guess: the issue's own text says a green run closes it)
#                              → if it is still red, comment the first failing gate, so the issue is alive
#   everything else          → announced once, then left to a human (a machine does not guess an intent)
#   nothing changed          → silence
#
# Usage: issue-watch.sh [--dry-run] [--status] [--install-timer]
# Exit: 0 ran · 1 a fault (named) · 2 usage.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'issue-watch.sh — READ THE ISSUES, and close the ones that are already solved.'; exit 0 ;; esac; fi
set -uo pipefail
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"
STATE=""; hoard_state_dir STATE; mkdir -p "$STATE"
SEEN="$STATE/issue-watch.json"; REPO="${ISSUE_WATCH_REPO:-zerwiz/ymir}"
DRY=0; STATUS=0
ORIG=("$@")
while [ $# -gt 0 ]; do case "$1" in --dry-run) DRY=1; shift;; --status) STATUS=1; shift;; *) shift;; esac; done
# plan 290 §3 — the shared law every outward door keeps (bin/forge/warden-lib.sh).
. "$ROOT/bin/forge/warden-lib.sh"
warden_begin issue-watch || exit 1
for _a in "${ORIG[@]}"; do
  if [ "$_a" = "--install-timer" ]; then
    # plan 290 rule 1: seating is the operator's decision for THIS machine, not the door's.
    warden_seat_allowed issue-watch || exit 3
    U="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"; mkdir -p "$U"
    # the units are the register's (config/units.yaml: issue-watch) and the one writer renders them against
    # the PINNED runtime, never the tree this door ran from (plan 269)
    bash "$ROOT/bin/engine/units.sh" write issue-watch --no-restart >/dev/null || { printf 'issue-watch: units.sh could not write the unit\n' >&2; exit 1; }
    systemctl --user daemon-reload 2>/dev/null || true
    systemctl --user enable --now issue-watch.timer >/dev/null 2>&1 || true
    printf 'issue-watch-timer[2]{unit,state}:\n  "%s","%s"\n' "$U/issue-watch.timer" "$(systemctl --user is-active issue-watch.timer 2>/dev/null)"
    exit 0
  fi
done
command -v gh >/dev/null 2>&1 || { printf 'issue-watch: gh missing\n' >&2; exit 1; }
# 2 · own repositories only · 3 · the machine's own identity (plan 290)
WARDEN_REPOS="$REPO"
warden_require_door || exit "${WARDEN_RC_NOT_HERE:-78}"
warden_require_repos "$REPO" || exit 3
warden_require_identity || warden_refused $?

issues=$(github_call gh issue list --repo "$REPO" --state open --json number,title,labels,createdAt 2>/dev/null); rc=$?
[ "$rc" = "$GITHUB_RC_TEMPFAIL" ] && github_tempfail issue-watch
[ "$rc" = 0 ] || { printf 'issue-watch: gh issue list failed for %s\n' "$REPO" >&2; exit 1; }
[ -n "$issues" ] || issues='[]'

say() {  # <message> <target>
  [ "$DRY" = 1 ] && return 0
  bash "$ROOT/bin/notify/send.sh" --source engine --severity HIGH --message "$1" \
    --key "issue-watch-$(printf '%s' "$1" | sha1sum | cut -c1-12)" ${2:+--target "$2"} >/dev/null 2>&1
}

python3 - "$SEEN" "$DRY" "$STATUS" <<PY > /tmp/iw.out
import json,sys,os,datetime
seen_path, dry, status = sys.argv[1], sys.argv[2]=='1', sys.argv[3]=='1'
issues = json.loads('''$issues''')
seen = {}
if os.path.exists(seen_path):
    try: seen = json.load(open(seen_path))
    except Exception: seen = {}
now = datetime.datetime.now(datetime.timezone.utc)
lines = []
for it in issues:
    n = str(it['number']); labels = [l['name'] for l in it.get('labels') or []]
    created = datetime.datetime.strptime(it['createdAt'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=datetime.timezone.utc)
    age_h = (now - created).total_seconds()/3600
    if not seen.get(n, {}).get('announced'):
        lines.append(f"issue #{n} {it['title'][:80]} — {','.join(labels) or 'no label'}, open {age_h:.0f}h")
        seen[n] = {'announced': True, 'title': it['title'], 'labels': labels}
print("\\n".join(lines) if lines else "issue-watch: nothing new")
json.dump(seen, open(seen_path,'w'), indent=1)
PY
head -50 /tmp/iw.out | while IFS= read -r line; do [ -n "$line" ] || continue; printf '%s\n' "$line"; case "$line" in issue\ #*) say "$line" "issue:$(printf '%s' "$line" | sed -E 's/^issue #([0-9]+).*/\1/')";; esac; done
[ "$STATUS" = 1 ] && printf 'issue-watch[1]{repo,open}:\n  "%s","%s"\n' "$REPO" "$(printf '%s' "$issues" | python3 -c 'import json,sys;print(len(json.load(sys.stdin)))')"
# 4 · every outward act is a Rune (plan 290 rule 4). Silence is not an act.
SAID_N="$(grep -c '^issue #' /tmp/iw.out 2>/dev/null || true)"
[ "${SAID_N:-0}" -gt 0 ] && warden_runes told "told the operator about ${SAID_N} issue(s) on $REPO" >/dev/null || true

# ── the red-main issue: close it when the tree it names is green ─────────────────────────────────
# one comment per (issue, commit, words): the key, not the clock, decides whether it is said again
brk() { YMIR_BREAKER_DIR="${YMIR_BREAKER_DIR:-$STATE/breaker}" bash "$ROOT/bin/agents/breaker.sh" "$@"; }
comment_once() {  # <issue> <body>
  local key said
  key="comment:$REPO#$1:$(git -C "$ROOT" rev-parse HEAD 2>/dev/null):$(printf '%s' "$2" | cksum | cut -d' ' -f1)"
  said="$(brk key claim "$key")" || { printf 'issue-watch: %s\n' "$said"; return 1; }
  if gh issue comment "$1" --repo "$REPO" --body "$2" >/dev/null 2>&1; then brk key done "$key" >/dev/null
  else brk key release "$key" >/dev/null; return 1; fi
}
# THE TWO ISSUES THAT ARE P-ROWS (plan 445): main-red (red main) and gate-budget (a slow gate).
# One P-row per issue, deduplicated by issue number; it moves to fixed when the issue closes.
prow() {  # <label> <state> <number> <title>
  [ "$DRY" = 0 ] || return 0
  bash "$ROOT/bin/forge/issue-prow.sh" --label "$1" --state "$2" --issue "$3" --title "$4" --repo "$REPO" \
    >/dev/null 2>&1 || true
}
if printf '%s' "$issues" | grep -q 'main-red\|main is red'; then
  row=$(printf '%s' "$issues" | python3 -c '
import json,sys
for i in json.load(sys.stdin):
    if any(l["name"]=="main-red" for l in (i.get("labels") or [])) or "main is red" in i["title"].lower():
        print(str(i["number"]) + "\t" + (i["title"] or "")); break')
  n="${row%%$'\t'*}"; title="${row#*$'\t'}"
  if [ -n "$n" ] && [ "$DRY" = 0 ]; then
    prow main-red open "$n" "$title"
    if timeout 900 bash "$ROOT/bin/gates/ci-verify.sh" >/tmp/iw-ci.log 2>&1; then
      comment_once "$n" "main is green again (\`bin/gates/ci-verify.sh\` PASS at $(git -C "$ROOT" rev-parse --short HEAD)). Closing, as this issue's own text asks."
      gh issue close "$n" --repo "$REPO" >/dev/null 2>&1 && say "issue #$n closed: main is green again" "issue:$n"
      prow main-red closed "$n" "$title"
      warden_runes closed "closed issue #$n on $REPO — bin/gates/ci-verify.sh answered green at $(git -C "$ROOT" rev-parse --short HEAD)" >/dev/null
    else
      first=$(grep -m1 '"FAIL"' /tmp/iw-ci.log | cut -c1-160)
      if comment_once "$n" "Still red. First failing gate: ${first:-see the run}"; then
        warden_runes commented "commented on issue #$n on $REPO — main still red; first failing gate: ${first:-unknown}" >/dev/null
      fi
    fi
  fi
fi
if printf '%s' "$issues" | grep -q 'gate-budget'; then
  row=$(printf '%s' "$issues" | python3 -c '
import json,sys
for i in json.load(sys.stdin):
    if any(l["name"]=="gate-budget" for l in (i.get("labels") or [])):
        print(str(i["number"]) + "\t" + (i["title"] or "")); break')
  n="${row%%$'\t'*}"; title="${row#*$'\t'}"
  [ -n "$n" ] && prow gate-budget open "$n" "$title"
fi
if [ "$DRY" = 0 ]; then
  closed=$(github_call gh issue list --repo "$REPO" --label gate-budget --state closed --limit 1 --json number,title 2>/dev/null || true)
  if [ -n "$closed" ] && [ "$closed" != "[]" ]; then
    row=$(printf '%s' "$closed" | python3 -c '
import json,sys
d=json.load(sys.stdin)
if d: print(str(d[0]["number"]) + "\t" + (d[0].get("title") or ""))' 2>/dev/null || true)
    n="${row%%$'\t'*}"; title="${row#*$'\t'}"
    [ -n "$n" ] && prow gate-budget closed "$n" "$title"
  fi
fi
