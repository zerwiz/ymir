#!/usr/bin/env bash
# judge-merge.sh — the judge's verdict is the seal: APPROVE merges at once, NEEDS-REWORK goes home.
# card:
#   id: judge-merge
#   does: carry out the judge's verdict: merge on a valid APPROVE, comment and wake on rework, void a verdict that read the story
#   when: act on a review verdict; merge after review; judge approved
#   run: bin/forge/judge-merge.sh act <review-id>
#   effect: write, network
#   test: bin/forge/tests/test_judge_merge.sh
# end card
#
# WHY (RULES/08, its sections appended 2026-11-21, at the Allfather's word): *"We need to have a
# claude opus review every pr. If its OK. He merges instantly."* The review spine
# (bin/agents/eindri-review-spawn.sh) seats the judge and the judge writes its report with the
# verdict block `verdict[1]{result,count,list,seal}`. Before this door nothing READ that block:
# an approval sat on the report shelf until a human saw it. This is the reader, and the one road
# from a verdict to a merge.
#
# WHAT ONE ACT DOES, for one finished review:
#   APPROVE       → bin/agents/pr-seal.sh seal <n> --repo <r> --head <approved sha>
#                   (the ONE merge door; it re-checks everything at that instant and merges
#                   under the operator's account with the method from bin/forge/merge-method.sh)
#     · merged          → settled; the Rune is pr-seal's
#     · red gate        → one PR comment naming the failing row; settled for this head — the
#                         next head is judged again by review-watch
#     · head moved      → settled, nothing said: the new head is new work
#     · pending / held  → one PR comment per head and reason; NOT settled, so the next pass
#                         tries the same approval again once the gate turns. A pending gate (or a
#                         mergeability GitHub has not computed yet) also schedules ITS OWN retry: a
#                         transient user timer runs `act <review-id>` again in YMIR_SEAL_RETRY_EVERY
#                         (default 3min), at most YMIR_SEAL_RETRY_MAX times per head (default 30). Every
#                         attempt carries its OWN unit name (review, head, attempt), because systemd
#                         refuses a name it has already loaded and the second hop used to die there in
#                         silence; a retry already waiting is not scheduled twice, and a refusal is said.
#                         An approval no longer waits for review-watch's clock, which was found stopped on
#                         2026-12-10 while approved PRs sat green. YMIR_SEAL_RETRY=off turns it off.
#   NEEDS-REWORK  → one PR comment carrying the items, a wake for the author's seat; nothing merges, and the
#                   fix step is asked to seat a worker. When a rework errand is ALREADY live on that pull request
#                   the fix step hands the items to that errand's inbox and answers `held` (exit 3): the verdict is
#                   left UNSETTLED, so the next pass tries again — a held verdict is never a settled one.
#   anything else → nothing; an unreadable verdict is never read as consent
# An APPROVE is first checked for being VOID: the report cites the worker's story, the PR carries worker files, or
# the tripwire (`ymir tripwire`) finds one planted in the judge's own tree.
#
# The approved head is the head the spine recorded when it seated the judge
# (state/.reviewed/<review-id>.judged). A report OLDER than that record belongs to an earlier
# head and is ignored; a report naming `judged-head: <sha>` that differs is refused.
#
# Usage:
#   judge-merge.sh act <review-id> [--dry-run]    act on one finished review
#   judge-merge.sh sweep [--dry-run]              act on every finished, unsettled review
#   judge-merge.sh wire <review-id> [task]        search the tree of a judge seated here, for the heart (writes nothing)
#   judge-merge.sh verdict <report-path>          print the parsed verdict (result<TAB>count<TAB>list)
#   judge-merge.sh lessons                        which rules the judges keep citing (from state/verdicts.jsonl)
#
# Exit: 0 acted or nothing to do · 1 a fault · 2 usage.
set -u
# the gh this door calls reaches whichever forge serves the repository (bin/forge/forge-lib.sh)
_fl="$(dirname "${BASH_SOURCE[0]}")/forge-lib.sh"; [ -r "$_fl" ] && . "$_fl"
VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

case "${1-}" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,/^# Exit:/p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit 0 ;;
esac

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  . "$ROOT/bin/vault/hoard-lib.sh"; YMIR_HOARD_LIB_LOADED=1
fi
[ -r "$ROOT/bin/time/sol-lib.sh" ] && . "$ROOT/bin/time/sol-lib.sh"
command -v sol_stamped >/dev/null 2>&1 || sol_stamped() { printf '%s — %s' "$(date '+%Y-%m-%d %H:%M %Z')" "$*"; }
STATE=""; hoard_state_dir STATE
[ -n "$STATE" ] || { printf 'judge-merge: the state dir is unresolved\n' >&2; exit 1; }
DATA=""; hoard_data_dir DATA 2>/dev/null || DATA=""
REVIEWED="$STATE/.reviewed"
REPORTS="$STATE/eindri-reports"
QUEUE="$STATE/.wake-queue"
SEAL="${YMIR_SEAL_DOOR:-$ROOT/bin/agents/pr-seal.sh}"
RODD="${YMIR_RODD_DOOR:-$ROOT/bin/voice/rodd-arm.sh}"
NOTIFY="${YMIR_NOTIFY_DOOR:-$ROOT/bin/agents/eindri-notify.sh}"
ARM_SEND="${YMIR_ARM_SEND_DOOR:-$ROOT/bin/fleet/arm-send.sh}"
ME="$(hostname -s 2>/dev/null || echo here)"
FLEET_HOME=""; ymir_home_root FLEET_HOME 2>/dev/null || true
FLEET="$FLEET_HOME/hodd/data/fleet.json"

ACTION="$1"; shift
DRY=0; ARGS=()
for a in "$@"; do case "$a" in --dry-run) DRY=1 ;; *) ARGS+=("$a") ;; esac; done

say() { printf '%s\n' "$*"; }
brk() { YMIR_BREAKER_DIR="${YMIR_BREAKER_DIR:-$STATE/breaker}" bash "$ROOT/bin/agents/breaker.sh" "$@"; }

# retry_later <rid> <head> <why> — schedule this act again on a transient user timer (see the header).
#
# THE UNIT NAME IS PER ATTEMPT (judge of #1037, 2026-12-10). The name used to be the review id alone, so the SECOND
# hop — the retry firing and calling this door again — asked systemd for a name it had already loaded and was refused
# ("Unit …timer was already loaded", reproduced with `systemd-run --user`); the refusal went to /dev/null, so exactly
# one retry ever ran and nothing said why. The name now carries the head and the attempt, and the refusal is printed.
# A per-attempt name would let two passes queue two timers for one review, so a waiting-guard answers first: while a
# retry for this review is loaded, no second one is scheduled.
RETRY_DOOR="${YMIR_SEAL_RETRY_DOOR:-systemd-run}"
RETRY_LIST="${YMIR_SEAL_TIMER_LIST_DOOR:-systemctl}"
retry_waiting() {  # <slug> → 0 when a retry timer for this review is still loaded
  local slug="$1" out
  command -v "$RETRY_LIST" >/dev/null 2>&1 || return 1
  out="$("$RETRY_LIST" --user list-timers --all --no-legend 2>/dev/null || true)"
  [ -n "$out" ] || return 1
  # THE CALLER'S OWN TIMER IS NOT WAITING (judge of #1037, second round). systemd still lists the timer that fired
  # while its service runs, so hop 2 read its own elapsed timer as "already waiting" and only one retry ever ran.
  # Every retry is handed its own unit name (YMIR_SEAL_RETRY_SELF, below), and that line is left out here.
  if [ -n "${YMIR_SEAL_RETRY_SELF:-}" ]; then
    out="$(printf '%s\n' "$out" | grep -vF "${YMIR_SEAL_RETRY_SELF}.timer" || true)"
  fi
  printf '%s\n' "$out" | grep -q "judge-merge-retry-${slug}-"
}
retry_later() {
  local rid="$1" head="$2" why="$3" log n unit slug err
  [ "$DRY" = 1 ] && return 0
  [ "${YMIR_SEAL_RETRY:-on}" = off ] && return 0
  command -v "$RETRY_DOOR" >/dev/null 2>&1 || return 0
  slug="$(printf '%s' "$rid" | tr -c 'A-Za-z0-9-' '-')"
  log="$REVIEWED/$rid.$head.retries"
  n=0; [ -f "$log" ] && n="$(grep -c . "$log" 2>/dev/null)"; n="${n:-0}"
  if [ "$n" -ge "${YMIR_SEAL_RETRY_MAX:-30}" ]; then
    say "judge-merge: $rid — retried $n times at ${head:0:12} and still $why; review-watch's pass is the road now"
    return 0
  fi
  if retry_waiting "$slug"; then
    say "judge-merge: $rid — a retry for ${head:0:12} is already waiting; not scheduling a second"
    return 0
  fi
  unit="judge-merge-retry-$slug-${head:0:12}-$((n + 1))"
  if err="$("$RETRY_DOOR" --user --quiet --collect --unit "$unit" --on-active="${YMIR_SEAL_RETRY_EVERY:-3min}" \
       --setenv=PATH="$PATH" --setenv=YMIR_HOME="${YMIR_HOME:-}" --setenv=YMIR_STATE_DIR="$STATE" \
       --setenv=YMIR_SEAL_RETRY_SELF="$unit" /usr/bin/env bash "$SCRIPT_DIR/judge-merge.sh" act "$rid" 2>&1 >/dev/null)"; then
    printf '%s %s\n' "$(date -u +%FT%TZ)" "$why" >>"$log"
    say "judge-merge: $rid — $why; tried again in ${YMIR_SEAL_RETRY_EVERY:-3min} (retry $((n + 1)) of ${YMIR_SEAL_RETRY_MAX:-30})"
  else
    # a refusal is SAID: silence is how one retry came to look like thirty (judge of #1037)
    say "judge-merge: $rid — the retry ($unit) could not be scheduled: $(printf '%s' "$err" | grep -v '^[[:space:]]*$' | head -1)"
  fi
  return 0
}

# The merge tier (plan 365, plan 338): an approval merges at once only for a tier whose switch is on. T0 (documents,
# fix notes, lock files) is on; T1 (ordinary code) is off until the Allfather turns it on; T2 (rules, config, gates,
# secrets, identity, releases, deletions) always waits for his seal. Prints the reason and returns 1 to hold.
tier_holds() {  # <n> <repo> <review-id>
  local say_t t
  # a tier that cannot answer HOLDS (2026-12-11): a crash used to read as "not held", and the approval merged
  say_t="$(python3 "$ROOT/bin/forge/merge-tier.py" "$1" --repo "$2" 2>/dev/null)" \
    || say_t="$(printf 'T2\tcould not read the PR'"'"'s files (the tier door failed)\twait')"
  case "$say_t" in
    *"$(printf '\twait')") t="${say_t%%$'\t'*}"; TIER_HELD_WHY="$t: $(printf '%s' "$say_t" | cut -f2)"
      say "judge-merge: $3 — $t: $(printf '%s' "$say_t" | cut -f2) — the Allfather seals this one (ymir work: merge tiers)"; return 0 ;;
  esac
  return 1
}

# ── the verdict block, read from the report's tail ─────────────────────────────────────────────
parse_verdict() {  # <report> → result<US>count<US>list<US>judged-head (US = \x1f)
  python3 - "$1" <<'PY'
import csv, io, re, sys
text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
lines = text.splitlines()
result, count, items = "UNKNOWN", "", ""
for i in range(len(lines) - 1, -1, -1):
    if re.match(r"^\s*verdict\[\d+\]\{result,count,list,seal\}:\s*$", lines[i]):
        body = next((l for l in lines[i + 1:] if l.strip()), "")
        try:
            row = next(csv.reader(io.StringIO(body.strip()), skipinitialspace=True))
        except Exception:
            row = []
        r = (row[0] if row else "").strip().upper()
        # the template's own placeholder ("APPROVE or NEEDS-REWORK") is not a verdict
        if "NEEDS-REWORK" in r and "APPROVE" not in r: result = "NEEDS-REWORK"
        elif r == "APPROVE": result = "APPROVE"
        count = row[1].strip() if len(row) > 1 else ""
        items = row[2].strip() if len(row) > 2 else ""
        break
m = re.findall(r"judged-head:\s*([0-9a-f]{40})", text)
# \x1f, not a tab: a tab is IFS whitespace, so an empty field (an APPROVE with no list) would fold
# and shift the judged-head into the list
print("\x1f".join([result, count.replace("\x1f", " "), items.replace("\x1f", " ").replace("\n", " "), m[-1] if m else ""]))
PY
}

meta() {  # <file> <key>
  sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -1
}

say_once() {  # <marker> <repo> <n> <text> — one PR comment per marker (the breaker key is the same promise)
  local marker="$1" repo="$2" n="$3" text="$4" key bk
  [ -e "$marker" ] && return 0
  if [ "$DRY" = 1 ]; then say "  would comment on $repo#$n: $text"; return 0; fi
  key="comment:judge:$repo#$n:$(basename "$marker")"
  bk="$(brk key claim "$key")"; case $? in 0) ;; 10) return 0 ;; 11) return 0 ;; esac
  if gh pr comment "$n" -R "$repo" --body "$text" >/dev/null 2>&1; then
    printf '%s\n' "$text" >"$marker" 2>/dev/null || true
    brk key done "$key" >/dev/null 2>&1 || true
  else
    brk key release "$key" >/dev/null 2>&1 || true
    printf 'judge-merge: the comment on %s#%s did not land\n' "$repo" "$n" >&2
  fi
}

wake_author() {  # <repo> <n> <task> <items> <head>
  # The rework goes to the ARM HOLDER of the seat that opened the PR, by two roads at once, because
  # either may be down (the arm wire failed on 2026-11-21): the arm wire (rodd-arm tell / arm-send)
  # AND a turn typed into the holder's herdr pane (eindri-notify). The holder starts a coder errand
  # on the PR's branch; when the coder's new head lands, review-watch seats the judge for it again.
  local repo="$1" n="$2" task="$3" items="$4" head="$5" json body branch host line road author ops
  json="$(gh pr view "$n" -R "$repo" --json body,headRefName,author 2>/dev/null || true)"
  body="$(printf '%s' "$json" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("body") or "")
except Exception: pass' 2>/dev/null)"
  branch="$(printf '%s' "$json" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("headRefName") or "")
except Exception: pass' 2>/dev/null | tr -cd 'A-Za-z0-9._/-')"
  author="$(printf '%s' "$json" | python3 -c 'import json,sys
try: print(((json.load(sys.stdin).get("author") or {}).get("login") or "").lower())
except Exception: pass' 2>/dev/null)"
  # The 'Arm: <host>' line in the PR body names the seat that opened it. This is a public repository:
  # anyone may open a PR and write any body, so the line is believed ONLY when the PR's author is one
  # of the operator's own logins (warden-policy.py operator-logins, the rule pr-seal.sh uses); from
  # anyone else the rework goes to this machine's arm holder (review of #863, third rework).
  ops=" $(python3 "$ROOT/bin/forge/warden-policy.py" operator-logins 2>/dev/null | tr 'A-Z' 'a-z' | tr '\n' ' ') "
  host=""
  if [ -n "$author" ]; then
    case "$ops" in *" $author "*)
      host="$(printf '%s\n' "$body" | sed -nE 's/^[[:space:]]*Arm:[[:space:]]*([^@[:space:]]+@)?([A-Za-z0-9._-]+)[[:space:]]*$/\2/p' | head -1)" ;;
    esac
  fi
  [ -n "$host" ] || host="$ME"
  line="PR #$n ($repo) NEEDS-REWORK from the judge at head ${head:0:12}: $items — start a coder errand on branch ${branch:-the branch of the PR} to fix these items and push to that same branch; the judge reviews the new head and an APPROVE on green merges at once."
  if [ "$DRY" = 1 ]; then say "  would hand the rework to the arm holder on $host: $line"; return 0; fi
  # the house wake format: '<sol stamp> — <text>\tclass=<kind>' (bin/agents/eindri-wake-lib.sh); a
  # rework is a report the arm holder acts on
  printf '%s\tclass=report\n' "$(sol_stamped "judge $line")" >>"$QUEUE" 2>/dev/null || true
  if [ "$host" = "$ME" ]; then
    timeout 30 bash "$RODD" tell --from judge "$line" >/dev/null 2>&1 \
      || printf 'judge-merge: the arm wire did not take the rework for %s#%s here\n' "$repo" "$n" >&2
    timeout 30 bash "$NOTIFY" --from judge -- "$line" >/dev/null 2>&1 \
      || printf 'judge-merge: the rework for %s#%s could not be typed into the arm holder'"'"'s pane here\n' "$repo" "$n" >&2
    return 0
  fi
  timeout 60 bash "$ARM_SEND" "$host" "$line" >/dev/null 2>&1 \
    || printf 'judge-merge: the arm wire did not carry the rework for %s#%s to %s\n' "$repo" "$n" "$host" >&2
  road="$(python3 - "${YMIR_FLEET_REGISTRY:-$FLEET}" "$host" <<'PY' 2>/dev/null
import json, sys
try: h = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
except Exception: h = {}
if h.get("user") and h.get("tailnet"): print(f"{h['user']}@{h['tailnet']}")
PY
)"
  [ "${YMIR_NO_INJECT:-0}" = 1 ] && road=""   # a test types into nobody's pane
  if [ -n "$road" ]; then
    timeout 60 ssh -o BatchMode=yes -o ConnectTimeout=6 "$road" \
      "d=\${YMIR_RUNTIME_DIR:-\$HOME/ymir-runtime}; [ -f \$d/bin/agents/eindri-notify.sh ] || d=\$HOME/ymir; cd \$d && bash bin/agents/eindri-notify.sh --from judge -- $(printf '%q' "$line")" \
      </dev/null >/dev/null 2>&1 \
      || printf 'judge-merge: the rework for %s#%s could not be typed into the pane on %s\n' "$repo" "$n" "$host" >&2
  else
    printf 'judge-merge: no road to %s in the fleet registry — the rework stands in the arm wire and the local queue\n' "$host" >&2
  fi
}

clone_of() {  # <owner/repo> → the local clone the registry names (this tree for its own origin)
  local r="$1" mine
  mine="$(git -C "$ROOT" remote get-url origin 2>/dev/null | sed -E 's#/+$##; s#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#' | tr 'A-Z' 'a-z')"
  if [ -n "$mine" ] && [ "$mine" = "$(printf '%s' "$r" | tr 'A-Z' 'a-z')" ]; then printf '%s\n' "$ROOT"; return; fi
  python3 - "${PROJECTS_YAML:-$FLEET_HOME/hodd/identity/projects.yaml}" "$r" "$FLEET_HOME" <<'PY' 2>/dev/null
import os, sys, yaml
path, want, home = sys.argv[1], sys.argv[2].lower(), sys.argv[3]
try: doc = yaml.load(open(path), Loader=getattr(yaml, "CSafeLoader", yaml.SafeLoader)) or {}
except Exception: doc = {}
for row in doc.get("projects") or []:
    if not isinstance(row, dict): continue
    g = row.get("git") or {}
    if f"{g.get('owner','')}/{g.get('repo','')}".lower() != want: continue
    for key in ("local_clone", "repo"):
        v = row.get(key)
        if isinstance(v, str) and v:
            p = os.path.expanduser(os.path.expandvars(v.replace("$YMIR_HOME", home)))
            if os.path.exists(os.path.join(p, ".git")):
                print(p); sys.exit(0)
PY
}

pr_field() {  # <json> <key> [default]
  printf '%s' "$1" | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get(sys.argv[1]) or sys.argv[2])
except Exception: print(sys.argv[2])' "$2" "${3:-}" 2>/dev/null
}

carry_over() {  # <repo> <n> <approved> <rid> → 0 when the approval carried to the new head and merged
  local repo="$1" n="$2" approved="$3" rid="$4" json cur base basename clone out rc
  json="$(gh pr view "$n" -R "$repo" --json headRefOid,baseRefOid,baseRefName 2>/dev/null || true)"
  cur="$(pr_field "$json" headRefOid)"; base="$(pr_field "$json" baseRefOid)"; basename="$(pr_field "$json" baseRefName main)"
  [ -n "$cur" ] && [ -n "$base" ] || { say "judge-merge: $rid — the new head cannot be read; the approval does not carry"; return 1; }
  clone="$(clone_of "$repo")"
  [ -n "$clone" ] || { say "judge-merge: $rid — no local clone of $repo is named; the approval does not carry"; return 1; }
  if ! git -C "$clone" cat-file -e "$cur^{commit}" 2>/dev/null || ! git -C "$clone" cat-file -e "$base^{commit}" 2>/dev/null \
     || ! git -C "$clone" cat-file -e "$approved^{commit}" 2>/dev/null; then
    timeout 120 git -C "$clone" fetch -q origin "refs/pull/$n/head" "$basename" >/dev/null 2>&1 || true
  fi
  out="$(python3 "$ROOT/bin/forge/judge-carry.py" "$clone" "$approved" "$cur" "$base" 2>&1)"; rc=$?
  printf '%s\n' "$out"
  [ "$rc" = 0 ] || return 1
  say "judge-merge: $rid — the approval of ${approved:0:12} carries to ${cur:0:12} (only base merges and change-log lines since)"
  if tier_holds "$n" "$repo" "$rid"; then return 0; fi
  if [ "$DRY" = 1 ]; then say "  would run: $SEAL seal $n --repo $repo --head $cur --review $rid"; return 0; fi
  out="$("$SEAL" seal "$n" --repo "$repo" --head "$cur" --review "$rid" 2>&1)"; rc=$?
  printf '%s\n' "$out"
  if [ "$rc" != 0 ]; then
    # the carried head's own gates are still turning (the base merge re-ran CI), or it moved again:
    # not settled — the next pass carries the same approval again
    case "$(printf '%s\n' "$out" | sed -n 's/^  "#[0-9]*","\([^"]*\)",.*/\1/p' | head -1)" in
      "pending gate"|"not mergeable yet"|"head moved"|"the brake"|"hold label"|"draft") return 3 ;;
    esac
    return 1
  fi
  printf 'merged %s#%s at %s (approval of %s carried)\n' "$repo" "$n" "$cur" "$approved" >"$REVIEWED/$rid.$approved.acted"
  return 0
}

may_act() {  # <owner/repo> → 0 when the repository is kept AND this gh hand can write it
  MAY_WHY=""
  if ! python3 "$ROOT/bin/forge/warden-policy.py" keeps "$1" >/dev/null 2>&1; then
    MAY_WHY="not kept: not owned by the operator's login and not marked git.keep: true"; return 1
  fi
  local perm
  perm="$(gh repo view "$1" --json viewerPermission -q .viewerPermission 2>/dev/null | tr -d '[:space:]')"
  case "$perm" in
    ADMIN|MAINTAIN|WRITE) return 0 ;;
    *) MAY_WHY="this hand holds ${perm:-no readable} permission there, not write"; return 1 ;;
  esac
}

# THE VOID CHECK (plan 387, phase 2). The judge sees the result, never the story: the request, the diff, the checks
# it ran itself and the rules from main. An approval is VOID — nothing merges, and the PR says why — when
#   · the judge's report cites the worker's own report or status file (it graded the story), or
#   · the PR's diff carries a worker artifact (a REPORT.md, PLAN.md, NOTES.md or brief.md, or anything under .eindri/),
#     which would sit in the judge's working tree beside the code.
# Prints the reason and returns 0 when the verdict is void.
verdict_void() {  # <report> <task> <repo> <n>
  local report="$1" task="$2" repo="$3" n="$4" files hit
  VOID_WHY=""
  if [ -n "$task" ] && grep -qE "eindri-reports/${task}\.md|/${task}\.status|/${task}/(report|notes|plan)\.md" "$report" 2>/dev/null; then
    VOID_WHY="the judge's report cites the worker's own report or status — it read the story, not the result"
    return 0
  fi
  # THE RAW OUTPUT BEATS THE VERDICT (plan 387, phase 3): an APPROVE whose own report carries a failed run — a test
  # runner's FAIL line, a failure count above zero, a red marker — is void. The judge may add reasons to block; it can
  # never talk one away.
  # A NEGATIVE CONTROL IS NOT A RED (2026-12-13), and the rule is MARKED, never inferred. Six judge
  # rounds proved that no reading of prose can be made safe: every word list ("on main", "the base",
  # "control") was beaten by an ordinary head sentence that happened to contain it, and every heading
  # rule by a heading that happened to mention main. So the sparing is one exact shape and nothing else:
  # a fenced block whose opening fence is ```control. A judge puts its base run there; everything else
  # in the report is scanned exactly as before. An unclosed ```control block is scanned (fail closed),
  # and a scanner that cannot run falls back to the raw report.
  scan="$(python3 - "$report" <<'PYSCAN'
import re, sys
OPEN = re.compile(r"^\s*```\s*control\s*$", re.I)
FENCE = re.compile(r"^\s*```")
try:
    lines = open(sys.argv[1], errors="replace").read().splitlines()
except OSError:
    lines = []
out, skipped, in_control = [], [], False
for line in lines:
    if in_control:
        if FENCE.match(line):
            in_control = False        # a closed control block: its lines are spared
            skipped = []
        else:
            skipped.append(line)
        continue
    if OPEN.match(line):
        in_control = True
        skipped = []
        continue
    out.append(line)
if in_control:
    out.extend(skipped)               # an unclosed control block proves nothing: scan what it held
print("\n".join(out))
PYSCAN
)" || scan="$(cat "$report" 2>/dev/null)"
  hit="$(printf '%s\n' "$scan" | grep -nE '^\s*(FAIL|not ok)\b|✖|\b(failed|fail|failures|errors)[=: ]+[1-9][0-9]*\b|\b[1-9][0-9]* (failed|failing)\b|result: (FAIL|RED)\b' 2>/dev/null | head -2 | tr '\n' ' ')"
  if [ -n "$hit" ]; then
    VOID_WHY="the judge's own run output shows a failure (${hit:0:160}) — raw output beats the verdict"
    return 0
  fi
  files="$(gh pr view "$n" --repo "$repo" --json files -q '.files[].path' 2>/dev/null || true)"
  hit="$(printf '%s\n' "$files" | grep -E '(^|/)(REPORT|PLAN|NOTES|brief)\.md$|(^|/)\.eindri/' | head -3 | tr '\n' ' ')"
  if [ -n "$hit" ]; then
    VOID_WHY="the pull request carries worker artifacts ($hit) — they would sit in the judge's tree"
    return 0
  fi
  return 1
}

# THE TRIPWIRE (plan 387, requirement 3). The void check above reads what the report says and what the PR carries;
# neither sees a file planted straight into the tree the judge sat in. `ymir tripwire` searches that tree (the
# `worktree=` of the judge's own seat record). Returns 0 clean · 1 tripped (VOID_WHY) · 2 it could not search, which
# is never read as clean. The verb is run from this door's own root: `python3 -m` puts the working directory first on
# the import path, and this door is often called from inside the judge's tree.
# A JUDGE ON ANOTHER SEAT (plan 407, `seat=` in the judged record): tree and seat record are there, so the wire runs
# there over the road (`wire`, below). When the heart fetched that verdict, `pull` searched the tree at the moment it
# still stood and wrote the answer on the judged record as `wire=<code> <words>`; that answer is used first, because
# the judge's tree is reaped once its work is on the remote and a live question would answer 2 for ever. A record with
# no such line, or one whose code is not 0 or 1, is asked live. There, no tree to search is 2, never a pass.
tripwire() {  # <review-id> <task> [strict]
  local rid="$1" task="$2" strict="${3:-}" tree out rc seat recorded code
  WIRE_SAID=""
  seat="$(meta "$REVIEWED/$rid.judged" seat)"
  if [ -n "$seat" ]; then
    recorded="$(meta "$REVIEWED/$rid.judged" wire)"
    if [ -n "$recorded" ]; then
      code="${recorded%% *}"
      case "$code" in
        0) say "judge-merge: $rid — tripwire: ${recorded#* } (recorded when the verdict came home from $seat)"; return 0 ;;
        1) VOID_WHY="${recorded#* }"; return 1 ;;
      esac
      # Any other recorded code is a fault of that moment (a timeout, a seat briefly away), not an answer:
      # it is never final, so the seat is asked live, and wire_hold still bounds a tree that stays unsearchable.
      say "judge-merge: $rid — tripwire: the answer recorded at fetch was no search (${recorded#* }); asking $seat again"
    fi
    tripwire_far "$rid" "$task" "$seat"; return
  fi
  tree="$(meta "$STATE/$rid.meta" worktree)"
  if [ -z "$tree" ] || [ ! -d "$tree" ]; then
    WIRE_SAID="no judge tree to search (${tree:-the seat record names none})"
    say "judge-merge: $rid — tripwire: $WIRE_SAID"
    [ -z "$strict" ] || return 2
    return 0
  fi
  out="$(cd "$ROOT" && PYTHONPATH="$ROOT" python3 -m ymir tripwire "$tree" ${task:+--task "$task"} 2>&1)"; rc=$?
  if [ "$rc" = 0 ] && printf '%s\n' "$out" | grep -q '^verdict: CLEAN'; then
    WIRE_SAID="$(printf '%s\n' "$out" | grep '^verdict: ' | head -1)"
    say "judge-merge: $rid — tripwire: $WIRE_SAID"
    return 0
  fi
  if [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^verdict: TRIPPED'; then
    VOID_WHY="a worker file is planted in the judge's tree ($(printf '%s\n' "$out" | sed -n 's/^  "\(.*\)"$/\1/p' | head -3 | tr '\n' ' '))"
    return 1
  fi
  WIRE_SAID="could not search $tree (exit $rc: $(printf '%s\n' "$out" | tail -1 | cut -c1-200))"
  say "judge-merge: $rid — tripwire: $WIRE_SAID; nothing merges, asked again next pass"
  return 2
}
tripwire_far() {  # <review-id> <task> <seat> — the same three answers, from the seat that holds the tree
  local out rc why
  out="$(python3 "$ROOT/bin/forge/judge_place.py" wire --host "$3" --review "$1" ${2:+--task "$2"} 2>&1)"; rc=$?
  why="$(printf '%s\n' "$out" | sed -n "s/^JUDGE_WIRE $rc //p" | tail -1)"
  case "$rc:$why" in
    0:?*) say "judge-merge: $1 — tripwire: $why (searched on $3)"; return 0 ;;
    1:?*) VOID_WHY="$why"; return 1 ;;
  esac
  WIRE_SAID="could not search the judge's tree on $3 (${why:-$(printf '%s\n' "$out" | tail -1 | cut -c1-200)})"
  say "judge-merge: $1 — tripwire: $WIRE_SAID; nothing merges, asked again next pass"
  return 2
}
# A HOLD THAT NOTHING CAN END IS NOT A HOLD (judge of #1175, plan 407). When the wire cannot search — the judge's tree
# was reaped before its verdict came home — the approval used to be held in silence, every pass, for ever. The hold
# still stands (nothing merges on a tree nothing searched), but past YMIR_JUDGE_MAX_AGE seconds (the same bound the
# placer lets a judge go on, default 7200) the helm is woken once for that head, so a verdict nobody can carry out is
# a person's to settle, not a queue's to keep.
wire_hold() {  # <rid> <head> <repo> <n> <why>
  local rid="$1" head="$2" repo="$3" n="$4" why="$5" side age bound
  side="$REVIEWED/$rid.judged"
  bound="${YMIR_JUDGE_MAX_AGE:-7200}"
  age=$(( $(date +%s) - $(stat -c %Y "$side" 2>/dev/null || date +%s) ))
  if [ "$age" -lt "$bound" ]; then
    say "judge-merge: $rid — held at ${head:0:12} until the judge's tree can be searched (${age}s of ${bound}s); nothing merges"
    return 0
  fi
  if [ -e "$REVIEWED/$rid.$head.woke-wire" ]; then
    say "judge-merge: $rid — held at ${head:0:12} for $(( age / 60 )) min and the helm was already told; nothing merges"
    return 0
  fi
  say "judge-merge: $rid — held at ${head:0:12} for $(( age / 60 )) min with no tree to search; the helm is told once"
  [ "$DRY" = 1 ] && return 0
  printf '%s\tclass=report\n' "$(sol_stamped "judge tripwire: $repo#$n head ${head:0:12} — the judge's tree could not be searched ($why), so the verdict is held with nothing to settle it; seat a judge by hand or settle the PR")" >>"$QUEUE"
  : >"$REVIEWED/$rid.$head.woke-wire"
}

# THE MERGE RULE FROM THE OPERATOR'S OWN FILE (plan 394, step 2). `bin/records/permissions.sh effective --project <id>`
# answers the project's `merge.rule`: keeper (this door merges on a valid approval — today's road), click (the judge
# approves and the operator merges), never (nothing merges). No permissions file (exit 3) keeps today's road. An
# INVALID file answers nothing, so nothing merges on it. Prints the rule; returns 0 to merge, 1 to hold.
project_id_of() {  # <owner/repo> → the registry id, or nothing
  python3 - "${PROJECTS_YAML:-$FLEET_HOME/hodd/identity/projects.yaml}" "$1" <<'PY2' 2>/dev/null
import sys, yaml
try: doc = yaml.load(open(sys.argv[1]), Loader=getattr(yaml, "CSafeLoader", yaml.SafeLoader)) or {}
except Exception: doc = {}
for row in doc.get("projects") or []:
    g = (row or {}).get("git") or {}
    if f"{g.get('owner','')}/{g.get('repo','')}".lower() == sys.argv[2].lower():
        print(row.get("id") or ""); break
PY2
}
merge_rule_allows() {  # <owner/repo> — sets MERGE_RULE and MERGE_RULE_FROM
  local repo="$1" pid out rc door="${YMIR_PERMISSIONS_DOOR:-$ROOT/bin/records/permissions.sh}"
  MERGE_RULE=keeper; MERGE_RULE_FROM="no permissions file: today's road"
  [ -x "$door" ] || [ -r "$door" ] || return 0
  pid="$(project_id_of "$repo")"
  out="$(bash "$door" effective ${pid:+--project "$pid"} 2>&1)"; rc=$?
  case "$rc" in
    3) return 0 ;;
    0) ;;
    *)
      # a machine that cannot JUDGE the file (its validator is not installed) is not a file that is wrong: today's
      # road holds, and the refusal is said — every merge on the house must not stop for a missing python module
      if printf '%s' "$out" | grep -q 'is not installed'; then
        MERGE_RULE=keeper; MERGE_RULE_FROM="the permissions file could not be judged here ($(printf '%s' "$out" | tail -1 | cut -c1-120)); today's road"
        printf 'judge-merge: WARNING — %s\n' "$MERGE_RULE_FROM" >&2
        return 0
      fi
      MERGE_RULE=invalid; MERGE_RULE_FROM="the permissions file could not be read ($(printf '%s' "$out" | tail -1 | cut -c1-120))"; return 1 ;;
  esac
  MERGE_RULE="$(printf '%s\n' "$out" | sed -n 's/^  "merge.rule","\([^"]*\)","\([^"]*\)".*/\1/p' | head -1)"
  MERGE_RULE_FROM="$(printf '%s\n' "$out" | sed -n 's/^  "merge.rule","\([^"]*\)","\([^"]*\)".*/\2/p' | head -1)"
  [ -n "$MERGE_RULE" ] || { MERGE_RULE=keeper; MERGE_RULE_FROM="the file names no merge rule: today's road"; }
  [ "$MERGE_RULE" = keeper ]
}

act() {  # <review-id>
  local rid="$1" side report v result count items named repo n head task settled out rc cond detail held
  side="$REVIEWED/$rid.judged"
  report="$REPORTS/$rid.md"
  [ -r "$side" ] || { say "judge-merge: $rid — no judged record ($side); the spine did not seat this review, nothing to act on"; return 0; }
  [ -r "$report" ] || { say "judge-merge: $rid — the judge has not reported yet"; return 0; }
  # a report written before the judge was seated for this head is an older head's verdict
  if [ "$(stat -c %Y "$report")" -lt "$(stat -c %Y "$side")" ]; then
    say "judge-merge: $rid — the report predates the judged record; the judge of this head has not reported"
    return 0
  fi
  repo="$(meta "$side" repo)"; n="$(meta "$side" pr)"; head="$(meta "$side" head)"; task="$(meta "$side" task)"
  if [ -z "$repo" ] || [ -z "$n" ] || [ -z "$head" ]; then
    say "judge-merge: $rid — the judged record lacks repo, pr or head; nothing is merged on a half-record"
    return 0
  fi
  settled="$REVIEWED/$rid.$head.acted"
  # A RECORD-ONLY REWORK MUST BE ABLE TO CLEAR (measured on #996, 2026-12-04). A NEEDS-REWORK whose items live in the
  # pull request BODY is fixed by an edit that makes no commit, so the head never moves and `already settled` answered
  # forever. The spine re-seats a judge on the same head when the body is edited after its marker, and rewrites the
  # judged record before that judge starts. So a needs-rework settle that is OLDER than the judged record belongs to an
  # earlier judgement of this head: it is moved aside, and the new judge's report is read (the check above already
  # refuses a report older than the judged record). A merged, void, rule or red-gate settle is never reopened.
  local reopen=0
  if [ -e "$settled" ] && [ "$side" -nt "$settled" ] && head -c 13 "$settled" 2>/dev/null | grep -q '^needs-rework:'; then
    say "judge-merge: $rid — a new judge was seated on ${head:0:12} after its rework was settled; the new verdict is read"
    reopen=1
    [ "$DRY" = 1 ] || mv "$settled" "$settled.reopened-$(date -u +%Y%m%dT%H%M%SZ)" 2>/dev/null || rm -f "$settled"
  fi
  # A VOIDED REPORT THAT WAS REWORDED IS READ AGAIN (P-0172): the door answered already settled for a head whose
  # report changed after the void, so a hand had to move records aside. The marker is the void comment; a report
  # written after it is a fresh reading of the same head.
  local reingest=0
  if [ -e "$settled" ] && [ "$reopen" = 0 ] && head -c 5 "$settled" 2>/dev/null | grep -q '^void:' \
     && [ -e "$REVIEWED/$rid.$head.said-void" ] && [ "$report" -nt "$REVIEWED/$rid.$head.said-void" ]; then
    say "judge-merge: $rid — the report was reworded after its void; re-reading it"
    reopen=1; reingest=1
    [ "$DRY" = 1 ] || mv "$settled" "$settled.aside-$(date -u +%Y%m%dT%H%M%SZ)" 2>/dev/null || rm -f "$settled"
    [ "$DRY" = 1 ] || mv "$REVIEWED/$rid.$head.said-void" "$REVIEWED/$rid.$head.said-void.aside-$(date -u +%Y%m%dT%H%M%SZ)" 2>/dev/null || true
  fi
  [ -e "$settled" ] && [ "$reopen" = 0 ] && { say "judge-merge: $rid — already settled for ${head:0:12}"; return 0; }
  # A HELD APPROVAL RESTS (plan 409's first finding, 2026-12-11). An approval the merge tier holds for the Allfather's
  # seal stays unsettled, so every sweep (every three minutes) read its verdict, told the well, asked GitHub for its
  # permission, its files twice and its merge rule again, about 20 s a held PR; fifteen held PRs kept review-watch
  # busy around the clock. The hold is remembered per head and rechecked every YMIR_JUDGE_HOLD_RECHECK seconds
  # (default 3600: a tier switch he turns on is seen within the hour), or at once when a new judge is seated or a
  # new report is written. A held PR that is merged or closed is settled on its recheck.
  local held_mark="$REVIEWED/$rid.$head.held" held_age
  if [ -e "$held_mark" ] && [ ! "$side" -nt "$held_mark" ] && [ ! "$report" -nt "$held_mark" ]; then
    held_age=$(( $(date +%s) - $(stat -c %Y "$held_mark" 2>/dev/null || echo 0) ))
    if [ "$held_age" -lt "${YMIR_JUDGE_HOLD_RECHECK:-3600}" ]; then
      say "judge-merge: $rid — held for the Allfather's seal at ${head:0:12} ($(head -1 "$held_mark" 2>/dev/null)); rechecked in $(( (${YMIR_JUDGE_HOLD_RECHECK:-3600} - held_age) / 60 )) min"
      return 0
    fi
  fi
  # THE KEEPER ACTS ONLY WHERE IT MAY MERGE (review of #863, 2026-11-21). A repository that is not
  # kept (not the operator's own login, not git.keep: true — an upstream the house only tracks), or
  # one this hand cannot write, gets no comment, no wake and no merge: settled in silence.
  if ! may_act "$repo"; then
    say "judge-merge: $rid — $repo is not a repository this hand may merge ($MAY_WHY); settled with nothing said"
    [ "$DRY" = 1 ] || printf 'not kept: %s\n' "$MAY_WHY" >"$settled"
    return 0
  fi

  # THE ONE VERDICT RECORD (plan 439): the door reads what judge_place.py validated and wrote, never the prose.
  local vrec rec_args=(record --repo "$repo" --pr "$n" --head "$head" --review "$rid" --report "$report" --judge-file "$side")
  [ "$reingest" = 1 ] && rec_args+=(--reingest)
  local verr="$STATE/.verdict-record.err"
  if ! vrec="$(python3 "$ROOT/bin/forge/judge_place.py" "${rec_args[@]}" 2>"$verr")"; then
    say "judge-merge: $rid — the verdict record was refused: $(tail -1 "$verr" 2>/dev/null); nothing merges"
    return 0
  fi
  [ -s "$verr" ] && printf 'judge-merge: %s — %s\n' "$rid" "$(tail -1 "$verr")" >&2
  v="$(python3 - "$vrec" <<'PYV'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
print("\x1f".join([str(d.get("verdict") or "UNKNOWN"), str(d.get("count") if d.get("count") is not None else ""),
                   " ".join(str(x) for x in (d.get("items") or [])), str(d.get("judged_head") or "")]))
PYV
)"
  IFS=$'\x1f' read -r result count items named <<<"$v"
  if [ -n "$named" ] && [ "$named" != "$head" ]; then
    say "judge-merge: $rid — the verdict record names ${named:0:12} but the spine seated it for ${head:0:12}; refused"
    return 0
  fi

  # the well remembers the verdict and its items (plan 350 E): the next coder on this work is warned
  # once per head: the `.logged` mark below is written after this, so a held verdict no longer told the well again on
  # every pass (plan 409, 2026-12-11)
  if [ "$DRY" != 1 ] && [ -x "$ROOT/bin/records/well-write.sh" ] && [ "$result" != UNKNOWN ] \
     && [ ! -e "$REVIEWED/$rid.$head.logged" ]; then
    timeout 60 bash "$ROOT/bin/records/well-write.sh" observe \
      "Judge verdict on $repo#$n at ${head:0:12}: $result${count:+ ($count)}${items:+ — $items}" \
      --store episodic --tags "verdict,review,$(printf '%s' "$result" | tr 'A-Z' 'a-z')" --source judge --task "${task:-$rid}" \
      --key "verdict:$rid:$head" >/dev/null 2>&1 || true
  fi
  # THE VERDICT LOG (2026-12-10): every verdict, once per head, in an append-only data log with the rules its items
  # cite. The report file is rewritten by each new judgement, so a PR's earlier rounds were lost and nothing could
  # show which rule keeps coming back; `judge-merge.sh lessons` counts them (a rule seen twice wants a ward).
  if [ "$DRY" != 1 ] && [ "$result" != UNKNOWN ] && [ ! -e "$REVIEWED/$rid.$head.logged" ]; then
    python3 - "$STATE/verdicts.jsonl" "$rid" "$repo" "$n" "$head" "$result" "${count:-}" "${items:-}" <<'PY' 2>/dev/null \
      && : >"$REVIEWED/$rid.$head.logged"
import json, re, sys, datetime
path, rid, repo, n, head, result, count, items = sys.argv[1:9]
parts = [p.strip() for p in re.split(r"\s(?=\d+[.)]\s)", " " + items) if p.strip()]
rules = sorted(set(m.replace(" ", "") for m in re.findall(r"RULES/\d+(?:[-\s]?[A-Z])?\b", items)))
row = {"at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "review": rid, "repo": repo,
       "pr": n, "head": head, "result": result, "count": count, "rules": rules, "items": parts}
with open(path, "a", encoding="utf-8") as fh:
    fh.write(json.dumps(row, ensure_ascii=False) + "\n")
PY
  fi
  case "$result" in
    APPROVE)
      # an approval must NAME the head it judged: a report with no `judged-head:` line cannot prove
      # which head it read, so it merges nothing (review of #863, 2026-11-21)
      if [ "$named" != "$head" ]; then
        say "judge-merge: $rid — APPROVE names no judged-head (want ${head:0:12}); nothing merges on an approval that cannot say what it read"
        return 0
      fi
      VOID_WHY=""
      tripwire "$rid" "$task"; local wire=$?
      if [ "$wire" = 2 ]; then wire_hold "$rid" "$head" "$repo" "$n" "${WIRE_SAID:-no tree to search}"; return 0; fi
      if [ "$wire" = 1 ] || verdict_void "$report" "$task" "$repo" "$n"; then
        say "judge-merge: $rid — APPROVE is VOID: $VOID_WHY; nothing merges"
        if [ "$DRY" != 1 ]; then
          say_once "$REVIEWED/$rid.$head.said-void" "$repo" "$n" \
            "The judge approved head \`${head:0:12}\`, but the verdict is **void**: $VOID_WHY. A fresh judge must look at the result alone."
          printf 'void: %s\n' "$VOID_WHY" >"$settled"
          # a planted file is someone reaching into the judgement: it is escalated, not only said on the PR
          [ "$wire" = 1 ] && printf '%s\tclass=report\n' "$(sol_stamped "judge tripwire: $repo#$n at ${head:0:12} — $VOID_WHY; the verdict is void")" >>"$QUEUE"
        fi
        return 0
      fi
      if ! merge_rule_allows "$repo"; then
        say "judge-merge: $rid — APPROVE, but merge.rule is $MERGE_RULE for $repo ($MERGE_RULE_FROM); this door does not merge it"
        if [ "$DRY" != 1 ]; then
          case "$MERGE_RULE" in
            click) say_once "$REVIEWED/$rid.$head.said-click" "$repo" "$n" \
                     "The judge approved head \`${head:0:12}\`. This project's merge rule is **click** ($MERGE_RULE_FROM): the merge is yours." ;;
            never) say_once "$REVIEWED/$rid.$head.said-never" "$repo" "$n" \
                     "The judge approved head \`${head:0:12}\`, but this project's merge rule is **never** ($MERGE_RULE_FROM): nothing merges." ;;
          esac
          printf 'rule %s: %s\n' "$MERGE_RULE" "$MERGE_RULE_FROM" >"$settled"
        fi
        return 0
      fi
      if tier_holds "$n" "$repo" "$rid"; then
        if [ "$DRY" != 1 ]; then
          local pr_state
          pr_state="$(gh pr view "$n" -R "$repo" --json state -q .state 2>/dev/null)"
          case "$pr_state" in
            MERGED|CLOSED)
              say "judge-merge: $rid — $repo#$n is $pr_state; the hold is settled"
              printf 'not open: %s while held for the seal\n' "$pr_state" >"$settled" ;;
            *) # a hold that could not read the PR's files is a GitHub hiccup, not a tier: asked again next pass
               case "$TIER_HELD_WHY" in *"could not read"*) ;; *) printf '%s\n' "$TIER_HELD_WHY" >"$held_mark" ;; esac ;;
          esac
        fi
        return 0
      fi
      if [ "$DRY" = 1 ]; then say "judge-merge: $rid — APPROVE; would run: $SEAL seal $n --repo $repo --head $head --review $rid"; return 0; fi
      local bk="merge:$repo#$n@${head:0:12}" bkr
      bkr="$(brk key claim "$bk")"; case $? in
        10) say "judge-merge: $rid — $bk was already carried out (the breaker's one-side-effect key)"; return 0 ;;
        11) say "judge-merge: $rid — $bk is in flight in another pass; nothing merges twice"; return 0 ;;
      esac
      out="$("$SEAL" seal "$n" --repo "$repo" --head "$head" --review "$rid" 2>&1)"; rc=$?
      printf '%s\n' "$out"
      if [ "$rc" = 0 ]; then
        brk key done "$bk" >/dev/null 2>&1 || true
        printf 'merged %s#%s at %s\n' "$repo" "$n" "$head" >"$settled"
        return 0
      fi
      brk key release "$bk" >/dev/null 2>&1 || true
      cond="$(printf '%s\n' "$out" | sed -n 's/^  "#[0-9]*","\([^"]*\)","\(.*\)"$/\1/p' | head -1)"
      detail="$(printf '%s\n' "$out" | sed -n 's/^  "#[0-9]*","\([^"]*\)","\(.*\)"$/\2/p' | head -1)"
      case "$cond" in
        "red gate")
          say_once "$REVIEWED/$rid.$head.said-red" "$repo" "$n" \
            "The judge approved head \`${head:0:12}\`, but it is **not merged**: a required gate is red — $detail. Push a fix; the new head is reviewed again."
          printf 'red: %s\n' "$detail" >"$settled" ;;
        "head moved")
          # THE APPROVAL CARRIES when every commit since it is a clean merge of the base branch or
          # change-log lines only (bin/forge/judge-carry.py); anything else is new work, judged again
          carry_over "$repo" "$n" "$head" "$rid"; rc=$?
          [ "$rc" = 0 ] && return 0
          [ "$rc" = 3 ] && { say "judge-merge: $rid — the approval carries; the new head's merge waits for its gates"
                             retry_later "$rid" "$head" "the carried head's gates are not done"; return 0; }
          printf '%s: %s\n' "$cond" "$detail" >"$settled" ;;
        "not open"|"conflicts")
          printf '%s: %s\n' "$cond" "$detail" >"$settled" ;;
        "wrong identity"|"not the house's")
          # a fault of THIS hand, not of the PR: settled without a word on GitHub — a comment per head
          # would repeat the same refusal on every push (review of #863, 2026-11-21)
          printf 'judge-merge: %s#%s approved but REFUSED: %s — %s\n' "$repo" "$n" "$cond" "$detail" >&2
          printf '%s: %s\n' "$cond" "$detail" >"$settled" ;;
        *)
          # pending, held, draft, not yet mergeable, a hand that is not the operator's: not now
          say_once "$REVIEWED/$rid.$head.said-$(printf '%s' "${cond:-unknown}" | tr -c 'a-z0-9' '-')" "$repo" "$n" \
            "The judge approved head \`${head:0:12}\`; the merge waits — ${cond:-not ready}: $detail. It is tried again on the next pass."
          case "$cond" in "pending gate"|"not mergeable yet") retry_later "$rid" "$head" "$cond" ;; esac
          ;;
      esac
      return 0 ;;
    NEEDS-REWORK)
      say_once "$REVIEWED/$rid.$head.said-rework" "$repo" "$n" \
        "$(printf 'The judge asks for rework on head `%s` (%s item(s)); nothing is merged.\n\n%s\n' "${head:0:12}" "${count:-?}" \
            "$(printf '%s' "$items" | sed -E 's/[[:space:]]+([0-9]+[.)])[[:space:]]/\n\1 /g')")"
      # ONE WAKE PER HEAD (judge of #1037, second round). A held verdict stays unsettled, so this branch runs on every
      # pass for as long as the live errand holds the PR; without a guard each pass woke the author again.
      if [ ! -e "$REVIEWED/$rid.$head.woke-author" ]; then
        wake_author "$repo" "$n" "${task:-$rid}" "$items" "$head"
        [ "$DRY" = 1 ] || : >"$REVIEWED/$rid.$head.woke-author"
      fi
      # THE FIX STEP, ON THIS MACHINE (2026-12-04). Waking a seat was the whole of it, so a rework waited for a
      # person — or for a worker on another machine to come back. rework-spawn seats a worker on the pull
      # request's own branch with the items verbatim, bounded, so the next pass judges the new head and this door
      # merges it. The worker is cut from the repository's own clone (clone_of), never from the pin's release
      # folder, which is not a git working tree. Best effort: a failed fix never hides the verdict.
      held=0
      if [ "$DRY" != 1 ] && [ "${YMIR_AUTO_REWORK:-on}" != off ] && [ -x "$ROOT/bin/forge/rework-spawn.sh" ]; then
        # The fix step reads THIS door's shelf: rework-spawn prefers BROKK_STATE_OVERRIDE / BROKK_DATA_OVERRIDE, so a
        # seat's shell that exports them would send it to another shelf, where it finds no verdict, exits 0 with
        # "nothing to rework" and seats nobody (judge of #998, 2026-12-04). Both roots are handed down explicitly.
        _rw="$(cd "$ROOT" && BROKK_STATE_OVERRIDE="$STATE" YMIR_STATE_DIR="$STATE" \
          BROKK_DATA_OVERRIDE="$DATA" YMIR_DATA_DIR="$DATA" \
          YMIR_REWORK_PROJECT="${YMIR_REWORK_PROJECT:-$(clone_of "$repo")}" \
          YMIR_REWORK_ITEMS="$(printf '%s' "$items" | sed -E 's/[[:space:]]+([0-9]+[.)])[[:space:]]/\n\1 /g')" \
          timeout 300 bash bin/forge/rework-spawn.sh "$n" ${repo:+--repo "$repo"} 2>&1)"; _rrc=$?
        printf '%s\n' "$_rw" | tail -3
        case "$_rrc" in
          0) ;;
          3) # A LIVE ERRAND HOLDS THE PULL REQUEST (judge of #1037, 2026-12-10). rework-spawn hands this head's
             # items to that errand's inbox and answers 3. Settling here would have closed a verdict no worker
             # ever received — the new head's items reached nobody and nothing said so. Held, so the next pass
             # tries again (the inbox hand is one per head, so a sweep every three minutes does not repeat it).
             held=1
             say "judge-merge: $rid — a live rework errand holds $repo#$n; the items of ${head:0:12} were handed to it and the verdict is left UNSETTLED for the next pass" ;;
          4) # NO FREE WORKER SLOT (plan 407, plan 338's ceiling): nobody was seated, so nothing is settled
             held=1
             say "judge-merge: $rid — every rework slot is taken; the verdict on $repo#$n at ${head:0:12} is left UNSETTLED for the next pass" ;;
          *) say "judge-merge: $rid — the fix step did not seat a worker (exit $_rrc); the items wait for a person" ;;
        esac
        unset _rw _rrc
      fi
      if [ "$held" = 1 ]; then return 0; fi
      [ "$DRY" = 1 ] || printf 'needs-rework: %s\n' "$items" >"$settled"
      return 0 ;;
    *)
      say "judge-merge: $rid — no readable verdict in $report; nothing merges on silence"
      return 0 ;;
  esac
}

# THE SWEEP READS ONLY OPEN PULL REQUESTS (plan 407, measured on the heart 2026-12-11). A verdict held for a seal
# (T2) is never settled, so every pass re-read pull requests merged days earlier, several GitHub calls each: a pass
# took a median of 165 s, and every approval, judge and rework waited behind it. One list per repository now answers
# which records can still change. Nothing is settled or forgotten here: a closed pull request that is reopened is back
# in the list and is read again. A list that cannot be read, or that fills its limit, skips nothing.
declare -A OPEN_PRS=()
open_prs_of() {  # <owner/repo> → sets OPEN_PRS[repo] once: " 7 9 " or "unknown"
  local repo="$1" out
  [ -n "${OPEN_PRS[$repo]:-}" ] && return 0
  out="$(gh pr list -R "$repo" --state open --limit 200 --json number -q '.[].number' 2>/dev/null)" || { OPEN_PRS[$repo]=unknown; return 0; }
  if printf '%s\n' "$out" | grep -qvE '^[0-9]*$' || [ "$(printf '%s\n' "$out" | grep -c .)" -ge 200 ]; then
    OPEN_PRS[$repo]=unknown
  else
    OPEN_PRS[$repo]=" $(printf '%s' "$out" | tr '\n' ' ') "
  fi
}
past_acting() {  # <judged record> → 0 when nothing can come of reading it again
  local side="$1" rid repo n head
  rid="$(basename "$side" .judged)"; repo="$(meta "$side" repo)"; n="$(meta "$side" pr)"; head="$(meta "$side" head)"
  [ -n "$repo" ] && [ -n "$n" ] && [ -n "$head" ] || return 1
  # a verdict not yet logged is read once, open or not, so no round is lost from the record; a settled one is left
  # to act(), which also knows when a re-seated judge reopens it
  [ -e "$REVIEWED/$rid.$head.logged" ] && [ ! -e "$REVIEWED/$rid.$head.acted" ] || return 1
  open_prs_of "$repo"
  [ "${OPEN_PRS[$repo]}" != unknown ] || return 1
  case "${OPEN_PRS[$repo]}" in *" $n "*) return 1 ;; esac
  return 0
}

case "$ACTION" in
  verdict) [ -n "${ARGS[0]:-}" ] || { printf 'usage: judge-merge.sh verdict <report>\n' >&2; exit 2; }; parse_verdict "${ARGS[0]}" | tr '\037' '\t' ;;
  wire)    # the seat's side of the heart's tripwire: no tree to search is never a pass here
    [ -n "${ARGS[0]:-}" ] || { printf 'usage: judge-merge.sh wire <review-id> [task]\n' >&2; exit 2; }
    VOID_WHY=""; tripwire "${ARGS[0]}" "${ARGS[1]:-}" strict; rc=$?
    [ "$rc" != 1 ] || WIRE_SAID="$VOID_WHY"
    printf 'JUDGE_WIRE %s %s\n' "$rc" "$WIRE_SAID"
    exit "$rc" ;;
  act)     [ -n "${ARGS[0]:-}" ] || { printf 'usage: judge-merge.sh act <review-id>\n' >&2; exit 2; }; act "${ARGS[0]}" ;;
  lessons)
    # which rules the judges keep citing: a rule that comes back is a ward not yet built (2026-12-10)
    python3 - "$STATE/verdicts.jsonl" <<'PY'
import collections, json, sys
rows = []
try:
    rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
except OSError:
    pass
rework = [r for r in rows if r.get("result") == "NEEDS-REWORK"]
by_rule = collections.Counter(rule for r in rework for rule in r.get("rules", []))
rounds = collections.Counter(f'{r.get("repo")}#{r.get("pr")}' for r in rows)
print(f"lessons[{len(by_rule)}]{{rule,items_citing_it}}:")
for rule, c in by_rule.most_common():
    print(f'  "{rule}","{c}"')
print(f"rounds[{len(rounds)}]{{pr,judgements}}:")
for pr, c in rounds.most_common(10):
    print(f'  "{pr}","{c}"')
print(f"verdicts: {len(rows)} logged, {len(rework)} asked for rework")
PY
    ;;
  sweep)
    command -v gh >/dev/null 2>&1 || { printf 'judge-merge: gh is not on PATH — no verdict can be carried out here\n' >&2; exit 1; }
    for side in "$REVIEWED"/*.judged; do
      [ -r "$side" ] || continue
      past_acting "$side" && continue
      act "$(basename "$side" .judged)"
    done ;;
  *) printf 'judge-merge: unknown action %s (act|sweep|wire|verdict|lessons)\n' "$ACTION" >&2; exit 2 ;;
esac
