#!/usr/bin/env bash
# nornir-job-private-scan.sh — the twice-daily sweep of the Ymir repository for things that belong in the home.
#
# Why it exists (his word, 2026-11-14): *"the ymirs repo are just the runtime and apps etc to be able to run ymirs
# functions and features"* — so a client name, a mailbox, a schedule, a plan, a key, an address or a private note in
# that repo is a leak, not a shortcut. This sweeps for them, and when it finds any it does not fix them itself: it
# writes the queue and sends an Eindri out, so the fix is a decision with an owner and the arm is told.
#
# Best practice it follows (read 2026-11-14): a pre-commit hook can be skipped with --no-verify and cannot see what is
# already in the tree; the server-side sweep is the safety net, it must run on the server's clock, and findings are
# reviewed by a person — every scanner has false positives, so this reports, it does not block.
#
# ONE CAPABILITY, ONE IMPLEMENTATION (2026-11-14, plan 287 §6 and this sweep's own PR #732). The halves divide so, and
# each half has exactly one owner:
#   · THE OPERATOR'S OWN WORDS and the generic shapes — a person, a client, a company, a mail domain, a machine, a
#     real tailnet host, a concrete private address — are judged by ONE engine, `bin/gates/agnostic-audit.sh`, which
#     reads `hodd/identity/public-deny.txt` from the home and never prints it. This job CALLS that engine over
#     `origin/main` (fetched fresh) and folds its verdict into the queue; it does not re-spell the match itself. The
#     engine is also the pre-push and CI ward, judging only what a push adds.
#   · THE SECRETS — a key, a token, a private-key header — are shape, not list. Their GATE is `bin/gates/secret-scan.sh`
#     (gitleaks over the staged diff and over every PR and main; PR #733, which also generates its rules from the same
#     home list) with `bin/gates/guards/secret-guard.sh` beside it in CI. This sweep keeps the two SECRET shapes it had
#     as a second pair of eyes that needs no binary — belt and braces, at the clock's moment, never the gate.
#   · THE CONTENT OF A RECORD (a mailbox, a phone number) is this job's own two rules, which no list can know.
# A leaked word is therefore named in one place, on one clock, and a secret in another — and neither re-implements the
# other.
#
#   nornir-job-private-scan.sh            sweep the working tree, write the queue, seat an errand on findings
#   nornir-job-private-scan.sh --report   same, print, do not seat
#   nornir-job-private-scan.sh --json     machine-readable
#   --fail-on-findings                    (any mode) exit 1 when there are findings — for a caller that gates
#
# Exit: 0 ran (whether or not there were findings — a finding is WORK IN THE QUEUE, not a broken job)
#       1 ran, and --fail-on-findings was asked for and there are findings
#       2 could not scan (no home, no repository) · 3 this machine cannot be named
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'nornir-job-private-scan.sh — the twice-daily sweep of the Ymir repository for things that belong in the home.'; exit 0 ;; esac; fi
set -uo pipefail

# The tree and the home are RESOLVED, never guessed (Rule 07). Until 2026-11-14 this line carried
# `$HOME/Documents/ymirhome` as its own default — a second place that knew where the hoard lives, which is
# exactly what `defaults-guard` exists to refuse. A sweep with an unresolved home has nowhere private to
# write its queue and might write another operator's, so it refuses and says which door was missing.
REPO="${YMIR_REPO:-$HOME/ymir}"
# THE ONE RESOLVER (Rule 07): the home is ASKED, never guessed — a hardcoded fallback path is the drift that made
# four scripts disagree about where the hoard lives (defaults-guard, 2026-11-14). No home, no queue: said, not invented.
HOME_DIR="${YMIR_HOME:-}"
if [ -z "$HOME_DIR" ] && [ -r "$REPO/bin/vault/hoard-lib.sh" ]; then
  # shellcheck source=bin/vault/hoard-lib.sh
  . "$REPO/bin/vault/hoard-lib.sh" 2>/dev/null || true
  if declare -f ymir_home_root >/dev/null 2>&1; then ymir_home_root HOME_DIR 2>/dev/null || true; fi
fi
[ -n "$HOME_DIR" ] || { printf 'private-scan: no Ymir home resolves (YMIR_HOME unset, no hoard-lib) — the queue has nowhere to live\n' >&2; exit 2; }
QUEUE="$HOME_DIR/state/private-scan/queue.md"
REPORT_DIR="$HOME_DIR/state/private-scan"
LOG="$REPORT_DIR/scan.log"
MODE=""
FAIL_ON_FINDINGS=0
for arg in "$@"; do
  case "$arg" in
    --fail-on-findings) FAIL_ON_FINDINGS=1 ;;
    --report|--json)    MODE="$arg" ;;
    "") ;;
    *) printf 'private-scan: unknown option %s (--report | --json | --fail-on-findings)\n' "$arg" >&2; exit 2 ;;
  esac
done

# A FINDING IS WORK, NOT A BROKEN JOB (2026-11-20, the Allfather). This job was scheduled twice a day and exited 1
# whenever it found anything, so every finding rang the operator's phone as a cron FAILURE — 63 of them, all the
# operator's own domain names written into the public tree — twice a day, for as long as nobody had time to triage.
# The findings are already written where work lives (the queue and the brief); failing the job adds nothing but
# noise. So a scan that RAN exits 0, and a scan that could not run still exits non-zero above and below.
findings_rc() { [ "$FAIL_ON_FINDINGS" = 1 ] && return 1; return 0; }

# A WORKTREE IS A CHECKOUT TOO (2026-11-14): `-d "$REPO/.git"` answered no for every Yggdrasil worktree, because a
# worktree's `.git` is a FILE that points at the shared gitdir — so the sweep refused to run on exactly the trees a
# worker forges in. The question is whether git can answer, not what the path is called.
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || { printf 'private-scan: no repository at %s\n' "$REPO" >&2; exit 2; }
# plan 290 §3 — the sweep writes the home's queue and seats an errand, so it acts outward: this machine
# must NAME the door. A sweep whose clock reached a box that does not own it refuses instead of acting.
. "$REPO/bin/forge/warden-lib.sh" 2>/dev/null || true
if declare -f warden_begin >/dev/null 2>&1; then
  warden_begin private-scan || { printf 'private-scan: this machine cannot be named from the fleet registry\n' >&2; exit 2; }
  warden_require_door || exit "${WARDEN_RC_NOT_HERE:-78}"
fi
# A missing ripgrep skips THIS half by name; the engine still runs, because the names are the half that must not go
# unjudged (RULES/25: a clean skip is a pass, a false clean is not).
HAVE_RG=1
command -v rg >/dev/null 2>&1 || { HAVE_RG=0; printf 'private-scan: note — no ripgrep here, so the SECRET and mailbox rules are SKIPPED; the words of the home are still judged\n' >&2; }
mkdir -p "$REPORT_DIR"

# ── what is looked for ────────────────────────────────────────────────────────────────────────────────────────
# Each rule is a regex and a category. The categories mirror what belongs in the home instead of here.
#   SECRET   a credential — never in a public repo, in any form (the shape half; secret-guard.sh owns the gate)
#   PERSON   a mailbox or a phone number — private data, Rule 04
#   AGNOSTIC the operator's own words and every generic shape — judged by bin/gates/agnostic-audit.sh, below,
#            against `hodd/identity/public-deny.txt`: a person, a client, a company, a mail domain, a machine,
#            a real tailnet host, a concrete private address. This job does not spell any of them itself.
rules() {
  cat <<'RULES'
SECRET	sk-[A-Za-z0-9]{20,}
SECRET	oc_sk_[A-Za-z0-9]{10,}
SECRET	gh[pousr]_[A-Za-z0-9]{20,}
SECRET	AKIA[0-9A-Z]{16}
SECRET	xox[baprs]-[A-Za-z0-9-]{10,}
SECRET	-----BEGIN [A-Z ]*PRIVATE KEY-----
SECRET	AGE-SECRET-KEY-1[A-Z0-9]{10,}
SECRET	re_[A-Za-z0-9]{20,}
SECRET	eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.
# ADDRESS, ADDRESS-LOW and BUSINESS used to be spelled here. They are not any more: the machines, the tailnet, the
# concrete private addresses and every name of the operator's are judged by bin/gates/agnostic-audit.sh against the
# home's own list, and two spellings of "a private address" is how one of them ends up wrong (the ward's own first
# spelling missed an entire private block for exactly this reason, 2026-11-14).
PERSON	[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.(?!test|example|invalid|local)\w{2,}
PERSON	\+?46[ -]?7[0-9]{1,2}[ -]?[0-9]{3}[ -]?[0-9]{2}[ -]?[0-9]{2}
RULES
}

# The names of people, clients and companies are read from the home by bin/gates/agnostic-audit.sh — the one engine —
# through `hodd/identity/public-deny.txt`. This job no longer keeps a second list (`nda-names.txt`), because a second
# list is a second truth and a silently missing one is a false clean.

# THIS FLEET'S OWN HOME PATHS ARE READ FROM THE HOME, NEVER HARDCODED (2026-11-14). `/home/<user>/` is the
# machine's address in the same sense as an IP, so baking one into this public script breaks the very rule the
# script exists to enforce — and the Rule-07 gate said so. `hodd/identity/machine-homes.txt` holds one path per
# line (`/home/<user>/`); absent, the rule is skipped AND SAID, because a silently missing rule is a false clean.
# Kept when the batch met main: the one engine judges the operator's words, and this judges the machines' homes.
homes_file="$HOME_DIR/hodd/identity/machine-homes.txt"
homes_rules=""
if [ -f "$homes_file" ]; then
  while IFS= read -r home_path; do
    case "${home_path:-}" in ''|'#'*) continue ;; esac
    homes_rules+="ADDRESS	$(printf '%s' "$home_path" | sed 's/[.]/\\./g')"$'\n'
  done < "$homes_file"
else
  printf 'private-scan: note — no %s, so no machine home paths are checked this run\n' "$homes_file" >&2
fi

# A false positive must be written down, not silently tolerated: the allow file lives in the home (private) and holds
# one regex per line — each with a comment saying why it is safe. A finding that matches is still counted as `allow`.
# THE ALLOW LIST LIVES IN config/, NOT state/ (carried from fix/agnostic-audit-job, 2026-11-14): `state/` is
# gitignored, so the REASON for every accepted finding would be lost on the next clone — and an allow list whose
# reasons are lost is an allow list nobody can audit. One path, and it is the one that travels.
allow_file="$HOME_DIR/hodd/config/private-scan-allow.txt"
findings=0
low=0
allowed=0
out="$REPORT_DIR/findings.txt"
: > "$out"

while IFS=$'\t' read -r cat pattern; do
  [ -z "${pattern:-}" ] && continue
  # exclude the guard itself, the docs that teach the patterns, and vendored/node_modules
  # THE EXCLUDES ARE RELATIVE TO THE REPO ROOT (2026-12-15): ripgrep matches `-g` globs against the
  # caller's cwd, and Nornir runs a row with cwd = the home, so the rooted search path escaped every
  # `!` rule and the ward scripts were reported as secrets. `cd "$REPO"` makes the excludes hold
  # whatever cwd the clock runs from.
  while IFS= read -r hit; do
    [ -z "$hit" ] && continue
    if [ -f "$allow_file" ] && printf '%s' "$hit" | grep -qvE '^\s*(#|$)' && \
       printf '%s' "$hit" | grep -qE -f <(grep -vE '^\s*(#|$)' "$allow_file") 2>/dev/null; then
      allowed=$((allowed+1)); continue
    fi
    printf '%s\t%s\n' "$cat" "$hit" >> "$out"
    findings=$((findings+1))
  done < <(cd "$REPO" && rg --no-heading --line-number --color never -e "$pattern" \
             -g '!node_modules' -g '!.git' -g '!docs/fixes/**' \
             -g '!bin/gates/guards/**' -g '!.pi/**' -g '!*.lock' \
             -g '!docs/features/**' -g '!RULES/**' \
             -g '!assets/reference/**' -g '!**/dist/**' -g '!**/build/**' \
             -g '!.yggdrasil/**' -g '!docs/**' -g '!apps/*/tickets/**' \
             "$REPO" 2>/dev/null | sed "s|^$REPO/||" | head -40)
done < <( { [ "$HAVE_RG" = 1 ] && rules || true; printf '%s' "$homes_rules"; } | sort -u )

# ── the one engine: the operator's words, and every generic shape ────────────────────────────────────────────
# `bin/gates/agnostic-audit.sh` is the census of the whole tree (and `--ref` of a fetched one), the ward a push
# meets, and the only reader of `hodd/identity/public-deny.txt`. This job asks it, and folds its verdict into the
# same queue, so a person triaging the sweep sees one list of places to look — not two scanners disagreeing.
ENGINE="$REPO/bin/gates/agnostic-audit.sh"
engine_ref=""
if [ -n "${YMIR_AUDIT_REF:-}" ]; then
  engine_ref="$YMIR_AUDIT_REF"
elif git -C "$REPO" rev-parse -q --verify origin/main >/dev/null 2>&1; then
  engine_ref="origin/main"
fi
# FRESH, OR SAID ALOUD: the census must read what main holds now, not what this copy last pulled.
if [ -z "${YMIR_OFFLINE:-}" ] && git -C "$REPO" rev-parse -q --verify origin >/dev/null 2>&1; then
  git -C "$REPO" fetch --quiet origin main 2>/dev/null \
    || printf 'private-scan: note — the fetch failed; the engine judged the %s this copy already carries\n' "${engine_ref:-tree}" >&2
fi
if [ -r "$ENGINE" ]; then
  # THE ENGINE'S MACHINE FACE, not its prose (2026-11-18). It used to parse the human report with a shape
  # regex; the engine now prints `path:line` per finding under `--paths-only`, so a block added to the
  # prose (the allowed ones) can never be read as a finding. The machine row still comes last, and its
  # `allowed` field is the count the engine accepted on a recorded reason in hodd/config/private-scan-allow.txt.
  ag_err="$REPORT_DIR/agnostic-audit.stderr"
  if [ -n "$engine_ref" ]; then
    ag_out="$( cd "$REPO" && YMIR_AUDIT_MAX_REPORT=100000 bash "$ENGINE" --ref "$engine_ref" --paths-only 2>"$ag_err" )" || true
  else
    ag_out="$( cd "$REPO" && YMIR_AUDIT_MAX_REPORT=100000 bash "$ENGINE" --paths-only 2>"$ag_err" )" || true
  fi
  while IFS= read -r where; do
    [ -n "$where" ] || continue
    printf 'AGNOSTIC\t%s\n' "$where" >> "$out"
    findings=$((findings+1))
  done < <(printf '%s\n' "$ag_out" | grep -E '^[^ ][^[:space:]]*:[0-9]+$')
  ag_row="$(printf '%s\n' "$ag_out" | grep -E '^  "' | head -1)"
  if [ -n "$ag_row" ]; then
    ag_allowed="$(printf '%s' "$ag_row" | awk -F'\",\"' '{print $5}' | tr -dc '0-9')"
    case "${ag_allowed:-}" in ''|*[!0-9]*) ag_allowed=0 ;; esac
    allowed=$((allowed + ag_allowed))
  fi
  grep -q 'NONE READ' "$ag_err" 2>/dev/null && \
    printf 'private-scan: note — the home holds no deny list, so only the generic shapes were judged (hodd/identity/public-deny.txt)\n' >&2
else
  printf 'private-scan: note — no bin/gates/agnostic-audit.sh in %s, so the operator'"'"'s words were NOT judged this run\n' "$REPO" >&2
fi

stamp="$(date -u +%FT%TZ)"
if [ "$MODE" = "--json" ]; then
  python3 - "$out" "$stamp" <<'PY'
import json,sys,collections
rows=[l.rstrip('\n').split('\t',1) for l in open(sys.argv[1]) if l.strip()]
by=collections.Counter(r[0] for r in rows)
print(json.dumps({"at":sys.argv[2],"count":len(rows),"by_category":dict(by),
                  "findings":[{"category":c,"where":w} for c,w in rows]},indent=2))
PY
  findings_rc; exit $?
fi

printf '%s private-scan: %s high · %s low · %s allowed in %s\n' "$stamp" "$findings" "$low" "$allowed" "$REPO" >> "$LOG"

if [ "$findings" -eq 0 ]; then
  printf 'private-scan: clean — %s high, %s low (%s)\n' "$findings" "$low" "$stamp"
  exit 0
fi

# ── the queue and the errand ────────────────────────────────────────────────────────────────────────────────
{
  printf '## %s — %s finding(s)\n\n' "$stamp" "$findings"
  awk -F'\t' '{printf "- **%s** `%s`\n", $1, $2}' "$out"
  printf '\n'
} >> "$QUEUE"

if [ "$MODE" = "--report" ]; then
  cat "$out" | head -40
  printf '\nprivate-scan: %s finding(s) — queued at %s\n' "$findings" "$QUEUE"
  findings_rc; exit $?
fi

# The operator hears it once, through the one hotline (plan 287 §6). It is reached ONLY on a finding: a clean run has
# already returned above, so a channel that says "still fine" twice a day can never exist.
if [ -r "$REPO/bin/notify/send.sh" ]; then
  bash "$REPO/bin/notify/send.sh" --source cron --severity MEDIUM \
    --key "private-scan:$(date +%F)" \
    --message "the public tree carries $findings thing(s) that belong in the home ($stamp); the queue is state/private-scan/queue.md" \
    >/dev/null 2>&1 || printf 'private-scan: the hotline could not be reached; the queue and the journal carry it\n' >&2
fi

# One heavy thing at a time (home contract, law 7): a scan is cheap, but the errand it seats is not free — and a second
# sweep while an errand is already working would duplicate the triage. So: seat only when no private-scan seat lives.
#
# MEASURED 2026-12-03: this guard grepped the command LINE for "yggdrasil/private-scan", but an idle seat's command
# line carries no worktree path — its worktree is its CWD — so the guard never saw the seats it had raised itself. It
# seated another on nearly every sweep and nothing closed the finished one: twelve sweeps since 19 November left seven
# idle shells on a machine with 11 GB.
#
# The guard now asks the ONE reader of herdr (bin/seat/herdr-agents.py, which matches the foreground cwd OR the cwd, so
# a seat that cd's inside its worktree is still seen) for its own seats, and decides by the ERRAND'S RECORD, never by
# herdr's agent_status alone — `done` means the agent ended its turn, not that its work is finished (herdr-agents.py
# counts `done` as LIVE). The house rule is bin/seat/seat-reap.sh's:
#   working                           → a living seat: hold the sweep
#   record terminal (done|failed|accepted|returned|closed)
#                                     → hand the seat to bin/seat/seat-reap.sh, the one closer; hold only if it stays
#   record needs-decision             → kept: it waits for the Allfather, never closed
#   anything else                     → kept, and said so
# Every close and every keep is printed. The pgrep stays as the last word for a seat started outside herdr.
private_scan_record_state() {  # the first word of the errand record's last line, or nothing
  local f="$HOME_DIR/state/private-scan.status"
  [ -r "$f" ] || return 0
  tail -n1 "$f" 2>/dev/null | awk '{print $1}' | tr -d ':'
}
private_scan_seats() {  # <worktree> -> `<pane>\t<state>` per seat standing in it (foreground cwd or cwd)
  local reader="$REPO/bin/seat/herdr-agents.py"
  [ -r "$reader" ] || return 0
  python3 "$reader" --json 2>/dev/null | python3 -c '
import json, sys
wt = sys.argv[1].rstrip("/")
try:
    ags = json.load(sys.stdin)
except Exception:
    raise SystemExit(0)
for a in ags or []:
    if wt in ((a.get("foreground_cwd") or "").rstrip("/"), (a.get("cwd") or "").rstrip("/")):
        print("%s\t%s" % (a.get("pane_id") or "?", a.get("agent_status") or "unknown"))
' "$1" 2>/dev/null || true
}
seat_lives() {  # 0 = a seat that must not be doubled stands; a finished one is handed to the reaper first
  local wt seats rec pane st live=0 reaped=0
  wt="$REPO/.yggdrasil/private-scan"
  if command -v herdr >/dev/null 2>&1 && [ -r "$REPO/bin/seat/herdr-agents.py" ]; then
    seats="$(private_scan_seats "$wt")"
    [ -n "$seats" ] || { pgrep -f "yggdrasil/private-scan" >/dev/null 2>&1; return $?; }
    rec="$(private_scan_record_state)"
    while IFS=$'\t' read -r pane st; do
      [ -n "${pane:-}" ] || continue
      if [ "$st" = working ]; then
        printf 'private-scan: seat %s is working — kept\n' "$pane"; live=1; continue
      fi
      case "$rec" in
        done|failed|accepted|returned|closed)
          reaped=1 ;;
        needs-decision)
          printf 'private-scan: seat %s (%s) kept — the errand waits for the Allfather (needs-decision)\n' "$pane" "$st"
          live=1 ;;
        *)
          printf 'private-scan: seat %s (%s) kept — the errand record says %s, not finished\n' "$pane" "$st" "${rec:-nothing}"
          live=1 ;;
      esac
    done <<<"$seats"
    if [ "$reaped" = 1 ] && [ "$live" = 0 ]; then
      printf 'private-scan: the errand record is %s — handing its seat to seat-reap\n' "$rec"
      bash "$REPO/bin/seat/seat-reap.sh" private-scan 2>&1 | sed 's/^/private-scan: seat-reap: /'
      if [ -n "$(private_scan_seats "$wt")" ]; then
        printf 'private-scan: the finished seat still stands (seat-reap kept it) — not seating another\n'
        live=1
      fi
    fi
    [ "$live" = 1 ] && return 0
    return 1
  fi
  pgrep -f "yggdrasil/private-scan" >/dev/null 2>&1
}

if seat_lives; then
  printf 'private-scan: %s finding(s) queued; an errand is already triaging — not seating another\n' "$findings"
  findings_rc; exit $?
fi

brief="$HOME_DIR/hodd/data/private-scan/brief.md"
mkdir -p "$(dirname "$brief")"
cat > "$brief" <<EOF
# private-scan — the twice-daily sweep found $findings thing(s) that belong in the home

**Sweep at** $stamp. **Findings:** $QUEUE (and $out).

Ymir's repository is the runtime and the apps — nothing private belongs in it. Your job:

1. Read every finding. For each one decide: **belongs in the home** (a record, a plan, a name, an address, a key) or
   **belongs in the repo** (a test fixture that is synthetic, a documented default, a pattern that only *matches* —
   false positives are expected and are the reason a person reads this).
2. Fix the ones that belong in the home, in the home: move the record to the right shelf under
   \`\$YMIR_HOME/hodd/\`, and remove it from the repository **by a commit** (never a bare delete: the repo is public and
   its history is permanent, so say in the commit what moved and why).
3. If a real secret was found: it is compromised the moment it is seen — say so in your report and name it for
   rotation. Do not paste the value anywhere.
4. Open ONE pull request with the fixes. Nothing merges without the Allfather.
5. Report to the arm in one message: what was found, what you moved, what you left and why, and what needs a human.

**Constraints:** do not run builds; this machine has 11 GB and it has died twice. No cron rows, no tunnels, no
compose changes. If a finding needs a decision you cannot make, put it in the report and stop.
EOF

printf 'private-scan: %s finding(s) — brief written, seating an errand\n' "$findings"
printf 'private-scan %s findings — see %s\n' "$findings" "$QUEUE"
( cd "$REPO" && bin/agents/einherjar-spawn.sh private-scan "$REPO" --mode direct-PR --harness pi \
    --model opencode-go/deepseek-v4.1-flash --force >>"$LOG" 2>&1 & )
findings_rc; exit $?
