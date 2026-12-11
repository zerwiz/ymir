#!/usr/bin/env bash
# plan.sh — the plan ledger: create the NEXT numbered plan and its index row.
# card:
#   id: plan-ledger
#   does: open, number and list the plans in a project's ledger
#   when: new plan; write a plan; plan number; list plans
#   run: bin/records/plan.sh new <slug> --title "<title>" --realm <realm> --project <project>
#   effect: write
# end card
#
#   plan.sh new <slug> --title "<title>" [--realm R] [--project P] [--from-meeting <id>] [--number N]
#       a number another plan holds (here or on origin) is refused, whatever the slug
#   plan.sh list                      # the ledger's rows (number · title · status)
#   plan.sh next                      # the number the next plan would take (read-only)
#   plan.sh from-meeting <id>         # the plans a meeting produced (reads the headers)
#   plan.sh shelves                   # every realm and project folder, and whether it has a shelf
#   add --new-shelf to `new` to open a known project's first shelf (never for an unknown one)
#
# `--from-meeting <id>` writes `from_meeting: <id>` into the plan's HEADER, in the same act
# as the plan is created — the join from a meeting to what it produced (plan 228 §5 · F5).
# The reverse join lives in `bin/records/meetings.sh plans <id>`, which reads these headers
# and refuses rather than guessing when a plan carries none.
#
# THE LEDGER (the house law): a plan belongs to whoever owns the work — plan 240.
#
#   --scope project   (default)  svartalfaheim/<realm>/projects/<project>/plans/
#   --scope realm     (company)  svartalfaheim/<realm>/plans/
#   --scope machine              hodd/machines/<host>/plans/
#   --scope personal             hodd/plans/
#
# Numbering is per shelf, after its index's highest; a number is never reused IN a shelf.
# A shelf under a scope that is allowed to grow (realm · machine · personal) is created on
# first use with its index; a PROJECT shelf is never created silently — an unknown project
# is a typo, and guessing it would file work in a directory nobody reads.
# Extracted from the Pi extension so every harness reaches it (behaviour in bin/).
set -uo pipefail
# the bash floor (RULES/05): macOS ships bash 3.2 — re-run under bash >= 4, or say how to get one
[ "${BASH_VERSINFO[0]:-0}" -ge 4 ] || { . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../fleet/ymir-platform.sh" && ymir_bash_floor "$@"; }
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
hoard="$(bash "$ROOT/bin/vault/hodd.sh" path 2>/dev/null || true)"
[ -n "$hoard" ] || { printf 'plan: no home (bin/vault/hodd.sh path answered nothing)\n' >&2; exit 1; }
HOME_DIR="$(dirname "$hoard")"
REALM="${YMIR_REALM:-work}"; PROJECT="${YMIR_PROJECT:-ymir}"
SCOPE="${YMIR_PLAN_SCOPE:-project}"; OWNER=""
REALM_GIVEN=0     # 1 when --realm is passed: then the realm is a fact, not a preference
NEW_SHELF=0       # 1 when --new-shelf is passed: a known project may get its first shelf
LEDGER=""

# ── the project's shelf is FOUND, after the arguments are read, never guessed ──
# WHY (2026-11-12): the shelf was resolved at the top of this file from the defaults, before
# `--realm` and `--project` were parsed, so `plan.sh new … --realm R --project P` filed the
# plan in the DEFAULT project's ledger. Three stubs for three other projects landed as plans
# 280–282 of another project's ledger. It also made every command fail in a home that has no
# project of the default name, which is any user's home but one. Now: any realm, any project,
# found by its folder; a name in two realms is refused with both named; a project folder with
# no shelf is refused unless --new-shelf says to open one.
resolve_project_ledger() {   # <project> — sets LEDGER or explains and returns 2
  local p="$1" base="$HOME_DIR/svartalfaheim" k d hits=() dirs=()
  [ -n "$p" ] || { printf 'plan: no project named (--project P)\n' >&2; return 2; }
  if [ -n "$REALM" ]; then
    for k in projects workspace; do
      [ -d "$base/$REALM/$k/$p/plans" ] && { LEDGER="$base/$REALM/$k/$p/plans"; return 0; }
    done
  fi
  if [ "$REALM_GIVEN" = 0 ]; then
    mapfile -t dirs < <(find "$base" -mindepth 3 -maxdepth 3 -type d \( -path "$base/*/projects/$p" -o -path "$base/*/workspace/$p" \) 2>/dev/null | sed -E 's#/(projects|workspace)/[^/]+$##' | sort -u)
    if [ "${#dirs[@]}" -gt 1 ]; then
      printf 'plan: REFUSED — a project called %s is in more than one realm; name it with --realm:\n' "$p" >&2
      for d in "${dirs[@]}"; do printf '  %s\n' "${d#$HOME_DIR/}" >&2; done
      return 2
    fi
    dirs=()
    for k in projects workspace; do
      mapfile -t hits < <(find "$base" -mindepth 4 -maxdepth 4 -type d -path "$base/*/$k/$p/plans" 2>/dev/null | sort)
      [ "${#hits[@]}" = 1 ] && { LEDGER="${hits[0]}"; return 0; }
      if [ "${#hits[@]}" -gt 1 ]; then
        printf 'plan: REFUSED — the project %s has a shelf in more than one realm; name it with --realm:\n' "$p" >&2
        for d in "${hits[@]}"; do printf '  %s\n' "${d#$HOME_DIR/}" >&2; done
        return 2
      fi
    done
  fi
  # no shelf: is there a project folder at all?
  if [ "$REALM_GIVEN" = 1 ]; then
    for k in projects workspace; do [ -d "$base/$REALM/$k/$p" ] && dirs+=("$base/$REALM/$k/$p"); done
  else
    mapfile -t dirs < <(find "$base" -mindepth 3 -maxdepth 3 -type d \( -path "$base/*/projects/$p" -o -path "$base/*/workspace/$p" \) 2>/dev/null | sort)
  fi
  if [ "${#dirs[@]}" = 0 ]; then
    printf 'plan: REFUSED — no project folder called %s%s; a plan is never filed for a project that does not exist.\n' "$p" "$([ "$REALM_GIVEN" = 1 ] && printf ' in the realm %s' "$REALM")" >&2
    printf 'plan: see every project and its shelf with  plan.sh shelves\n' >&2
    return 2
  fi
  if [ "${#dirs[@]}" -gt 1 ]; then
    printf 'plan: REFUSED — a project folder called %s is in more than one realm; name it with --realm:\n' "$p" >&2
    for d in "${dirs[@]}"; do printf '  %s\n' "${d#$HOME_DIR/}" >&2; done
    return 2
  fi
  if [ "$NEW_SHELF" = 1 ]; then
    LEDGER="${dirs[0]}/plans"
    mkdir -p "$LEDGER" || { printf 'plan: cannot create %s\n' "$LEDGER" >&2; return 2; }
    [ -f "$LEDGER/README.md" ] || printf '# %s — the plans\n\nOne file per plan, numbered in order, never renumbered. A plan is appended to, never rewritten.\n\n| # | Plan | State |\n|---|---|---|\n' "$p" > "$LEDGER/README.md"
    printf 'plan: opened the first shelf for %s at %s\n' "$p" "${LEDGER#$HOME_DIR/}" >&2
    return 0
  fi
  printf 'plan: REFUSED — the project %s (%s) has no plans shelf yet; open one with --new-shelf\n' "$p" "${dirs[0]#$HOME_DIR/}" >&2
  return 2
}

# ── the scopes (plan 240) — a plan belongs to whoever owns the work ───────────
seed_shelf_index() {   # <scope> <owner> — the shelf's own index, written once
  local scope="$1" owner="$2" f="$LEDGER/README.md"
  [ -f "$f" ] && return 0
  {
    case "$scope" in
      machine)
        printf '# %s'"'"'s plans — the machine'"'"'s own ledger\n\n' "$owner"
        printf '**A machine plans for itself here.** Its power, its thermals, its fans, its rail, its repairs —\n'
        printf 'deliberately *not* a project'"'"'s ledger, because a plan belongs to whoever owns the work.\n\n' ;;
      realm|company)
        printf '# %s — the realm'"'"'s plans\n\n' "$owner"
        printf '**A company (realm) plans for itself here** — strategy, money, the house'"'"'s own work —\n'
        printf 'deliberately *not* a project'"'"'s ledger (plan 240).\n\n' ;;
      personal)
        printf '# The Allfather'"'"'s plans\n\n'
        printf '**His own working plans live here** — personal work, schedules, errands that belong to no project\n'
        printf 'and no machine (plan 240).\n\n' ;;
      *)  printf '# Plans — %s\n\n' "$owner" ;;
    esac
    printf '```\nplan[4]{rule,why}:\n'
    printf '  "numbering is per shelf","%s 001 is this shelf'"'"'s first plan; no number is reused within a shelf"\n' "$owner"
    printf '  "one index: this file","every plan gets a row here, in the same change that creates it"\n'
    printf '  "the owner is in the plan header","owner · owner_name, so a plan keeps its provenance if it ever moves"\n'
    printf '  "the state is in the plan header","Status: open|building|blocked|owed|parked|superseded|done — written at birth, measured by bin/records/plans-state.sh, never guessed from age"\n'
    printf '```\n\n'
    printf 'The **State** column below is a reading of each plan'"'"'s header, not a second truth. The door\n'
    printf '`bin/records/plans-state.sh` reads every shelf the project registry names and answers, per plan,\n'
    printf 'whether it is done and what proves it; `bin/day/day.sh plans` prints the open ones. A plan whose\n'
    printf 'state nothing measures is reported open — silence is not finished work.\n\n## The plans\n'
  } > "$f"
}

set_ledger_for_scope() {   # <scope> <owner> — resolve (and, where legal, create) the shelf
  local scope="$1" owner="$2"
  case "$scope" in
    project) resolve_project_ledger "$owner" || return 2 ;;
    realm|company)
      [ -n "$owner" ] || { printf 'plan: --scope realm needs --owner <realm>\n' >&2; return 2; }
      LEDGER="$HOME_DIR/svartalfaheim/$owner/plans" ;;
    machine)
      [ -n "$owner" ] || owner="${HOSTNAME%%.*}"
      LEDGER="$HOME_DIR/hodd/machines/$owner/plans" ;;
    personal) LEDGER="$HOME_DIR/hodd/plans" ;;
    *) printf 'plan: unknown scope %s (project|realm|machine|personal)\n' "$scope" >&2; return 2 ;;
  esac
  [ "$scope" = project ] && return 0
  mkdir -p "$LEDGER" 2>/dev/null || { printf 'plan: cannot create %s\n' "$LEDGER" >&2; return 2; }
  seed_shelf_index "$scope" "${owner:-$REALM}"
  return 0
}

# ── Rule 45 — a number is taken from the CURRENT ledger, never from a stale one ──
# WHY (2026-11-04): this seat sat seven commits behind origin, asked for the next
# number, and was told 182. The plan was written — but another machine had taken 182
# the same day, so two plans shared a number and one had to be renumbered. Numbering
# is a DISTRIBUTED allocation: the ledger is git, and an allocation without a fetch
# is a guess dressed as a fact.
ledger_state() {   # fresh | behind:<n> | unverified:<why>
  local repo br behind
  command -v git >/dev/null 2>&1 || { printf 'unverified:no git on PATH'; return 0; }
  repo="$(git -C "$LEDGER" rev-parse --show-toplevel 2>/dev/null)" || { printf 'unverified:the home is not a git repository'; return 0; }
  [ "${YMIR_OFFLINE:-0}" = "1" ] && { printf 'unverified:YMIR_OFFLINE=1'; return 0; }
  git -C "$repo" fetch --quiet --prune origin 2>/dev/null || { printf 'unverified:origin is unreachable'; return 0; }
  br="$(git -C "$repo" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"
  br="${br:-main}"
  git -C "$repo" rev-parse --verify -q "origin/$br" >/dev/null 2>&1 || { printf 'unverified:origin/%s is missing' "$br"; return 0; }
  behind="$(git -C "$repo" rev-list --count "HEAD..origin/$br" 2>/dev/null || printf 0)"
  if [ "${behind:-0}" = "0" ]; then printf 'fresh'; else printf 'behind:%s' "$behind"; fi
}

# READING a number is harmless; TAKING one is not. Only `new` calls this.
refuse_stale_ledger() {
  local s repo; s="$(ledger_state)"
  case "$s" in
    fresh) : ;;
    behind:*)
      if [ "${YMIR_ALLOW_STALE_LEDGER:-0}" = "1" ]; then
        printf 'plan: WARNING — the ledger is %s commit(s) behind origin and a number was taken anyway (YMIR_ALLOW_STALE_LEDGER=1)\n' "${s#behind:}" >&2
      else
        repo="$(git -C "$LEDGER" rev-parse --show-toplevel 2>/dev/null)"
        printf 'plan: REFUSED — the ledger is %s commit(s) behind origin, so the next number is not this seat to take.\n' "${s#behind:}"
        printf 'plan: it may already belong to a plan written elsewhere (that is how 182 was written twice, 2026-11-04).\n'
        printf 'plan: run  git -C "%s" pull --ff-only  then ask again; the ledger is %s\n' "$repo" "$LEDGER"
        printf 'plan: loud override when you know better:  YMIR_ALLOW_STALE_LEDGER=1\n'
        return 1
      fi ;;
    unverified:*)
      printf 'plan: note — the ledger is UNVERIFIED against origin (%s): a number taken now may already be taken elsewhere.\n' "${s#unverified:}" >&2 ;;
  esac
  return 0
}

# The next number is after the highest the LEDGER has AND the highest the project's BOARD has (2026-11-22: two seats
# each took 352 twenty minutes apart, before either had pushed). The board is the one place every seat writes to at
# once, so it closes the window a fetch cannot. A seat with no road to the board uses the ledger alone, and says so.
board_highest() {
  [ "${YMIR_PLAN_BOARD_CHECK:-1}" = 1 ] || return 0
  local who="${OWNER:-$PROJECT}"; [ -n "$who" ] || return 0
  timeout "${YMIR_PLAN_BOARD_TIMEOUT:-45}" bash "$ROOT/bin/boards/plan-sync.sh" --project "$who" --highest 2>/dev/null | tail -1 | grep -E '^[0-9]+$' || true
}
# NO LEDGER, NO NUMBER (plan 389). With an empty LEDGER every read below answered "nothing", so the board's
# highest alone became the next number — a taken one — and `new` wrote to the filesystem root.
require_ledger() {
  [ -n "$LEDGER" ] && [ -d "$LEDGER" ] && return 0
  printf 'plan: REFUSED — no ledger directory was resolved (%s); no number is answered and nothing is written\n' "${LEDGER:-empty}" >&2
  return 2
}
# The highest number origin's copy of this shelf holds, as last fetched: a seat that overrides the stale
# refusal still never takes a number it can already see is taken.
origin_highest() {
  local repo rel br
  repo="$(git -C "$LEDGER" rev-parse --show-toplevel 2>/dev/null)" || return 0
  rel="$(git -C "$LEDGER" rev-parse --show-prefix 2>/dev/null)"
  br="$(git -C "$repo" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"; br="${br:-origin/main}"
  git -C "$repo" ls-tree --name-only "$br" "$rel" 2>/dev/null | sed 's#.*/##' | grep -oE '^[0-9]+' | sort -n | tail -1
}
# A NUMBER NAMES ONE PLAN (plan-ledger hygiene, 2026-12-11: 29 numbers each named two files). The holders of
# a number are every plan file that carries it, here or in origin's copy of the shelf, whatever its slug.
number_holders() {   # <n> — one file name per line, empty when the number is free
  local repo rel br
  {
    ls "$LEDGER" 2>/dev/null
    if repo="$(git -C "$LEDGER" rev-parse --show-toplevel 2>/dev/null)"; then
      rel="$(git -C "$LEDGER" rev-parse --show-prefix 2>/dev/null)"
      br="$(git -C "$repo" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"; br="${br:-origin/main}"
      git -C "$repo" ls-tree --name-only "$br" "$rel" 2>/dev/null | sed 's#.*/##'
    fi
  } | grep -E "^0*$1-.*\.md$" | sort -u
}
refuse_reused_number() {   # <n> <holders>
  printf 'plan: REFUSED — number %s is already taken by:\n' "$1" >&2
  printf '%s\n' "$2" | sed 's/^/  /' >&2
  printf 'plan: a number is never reused; run  plan.sh new  again without --number to take the next free one\n' >&2
}
next_number() {
  local a c
  a="$(ls "$LEDGER" 2>/dev/null | grep -oE '^[0-9]+' | sort -n | tail -1)"; a="${a:-0}"
  for c in "$(origin_highest)" "$(board_highest)"; do
    [ -n "$c" ] && [ "$((10#$c))" -gt "$((10#$a))" ] && a="$c"
  done
  echo $((10#$a + 1))
}

case "${1:-}" in
  -h|--help|"") sed -n '2,28p' "$0" | sed '/^# card:$/,/^# end card$/d; s/^# \{0,1\}//'; exit 0 ;;
  next)
    # next [--scope S] [--owner O] [--all]
    shift; while [ $# -gt 0 ]; do case "$1" in
      --scope) SCOPE="${2-}"; shift 2 ;;
      --owner) OWNER="${2-}"; shift 2 ;;
      --realm) REALM="${2-}"; REALM_GIVEN=1; shift 2 ;;
      --project) PROJECT="${2-}"; shift 2 ;;
      --all) SCOPE="all"; shift ;;
      *) shift ;;
    esac; done
    if [ "$SCOPE" = all ]; then
      printf 'shelves[5]{scope,owner,path,next}\n'
      for d in "$HOME_DIR"/svartalfaheim/*/plans "$HOME_DIR"/svartalfaheim/*/projects/*/plans "$HOME_DIR"/svartalfaheim/*/workspace/*/plans \
               "$HOME_DIR"/hodd/machines/*/plans "$HOME_DIR"/hodd/plans; do
        [ -d "$d" ] || continue
        LEDGER="$d"
        printf '  "%s","%s","%s","%s"\n' "$(basename "$(dirname "$d")")" "$(basename "$d")" "${d#$HOME_DIR/}" "$(next_number)"
      done
      exit 0
    fi
    set_ledger_for_scope "$SCOPE" "${OWNER:-$PROJECT}" || exit 2
    require_ledger || exit 2
    n="$(next_number)"; printf '%s\n' "${n:-1}" ;;
  list)
    # list [--scope S] [--owner O] [--all]
    shift; ALL=0; while [ $# -gt 0 ]; do case "$1" in
      --scope) SCOPE="${2-}"; shift 2 ;;
      --owner) OWNER="${2-}"; shift 2 ;;
      --realm) REALM="${2-}"; REALM_GIVEN=1; shift 2 ;;
      --project) PROJECT="${2-}"; shift 2 ;;
      --all) ALL=1; shift ;;
      *) shift ;;
    esac; done
    if [ "$ALL" = 1 ]; then
      for d in "$HOME_DIR"/svartalfaheim/*/projects/*/plans "$HOME_DIR"/svartalfaheim/*/plans \
               "$HOME_DIR"/hodd/machines/*/plans "$HOME_DIR"/hodd/plans; do
        [ -f "$d/README.md" ] || continue
        printf '# %s\n' "${d#$HOME_DIR/}"
        grep -hE '^\| [0-9]+ \|' "$d/README.md" 2>/dev/null | sed -E 's/^\| ([0-9]+) \| \[([^]]*)\].*/  #\1 \2/' | tail -20
        grep -hE '^- \*\*[0-9]+\*\*|^- \*\*[0-9]{4}\*\*' "$d/README.md" 2>/dev/null | sed -E 's/^- \*\*([0-9]+)\*\* [—-] \[(.*)\]\(.*/  #\1 \2/' | tail -20
      done
      exit 0
    fi
    set_ledger_for_scope "$SCOPE" "${OWNER:-$PROJECT}" || exit 2
    grep -hE '^\| [0-9]+ \|' "$LEDGER/README.md" 2>/dev/null | sed -E 's/^\| ([0-9]+) \| \[([^]]*)\].*/#\1 \2/' | tail -20
    grep -hE '^- \*\*[0-9]+\*\*' "$LEDGER/README.md" 2>/dev/null | sed -E 's/^- \*\*([0-9]+)\*\* [—-] \[(.*)\]\(.*/  #\1 \2/' | tail -20 ;;
  new)
    slug="${2:-}"; shift 2 2>/dev/null || true
    title=""; from_meeting=""; priority="none"; want=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --title) title="${2-}"; shift 2 ;;
        --number) want="${2-}"; [ -n "$want" ] || want=missing; shift; [ $# -gt 0 ] && shift ;;
        --realm) REALM="${2-}"; REALM_GIVEN=1; shift 2 ;;
        --project) PROJECT="${2-}"; shift 2 ;;
        --new-shelf) NEW_SHELF=1; shift ;;
        --scope) SCOPE="${2-}"; shift 2 ;;
        --owner) OWNER="${2-}"; shift 2 ;;
        --from-meeting) from_meeting="${2-}"; shift 2 ;;
        --priority) priority="${2-none}"; shift 2 ;;
        *) shift ;;
      esac
    done
    [ -n "$slug" ] && [ -n "$title" ] || { printf 'plan: new needs <slug> and --title\n' >&2; exit 2; }
    case "$want" in *[!0-9]*) printf 'plan: --number takes digits\n' >&2; exit 2 ;; esac
    case "$priority" in urgent|high|medium|low|none) ;; *) printf 'plan: --priority is urgent|high|medium|low|none\n' >&2; exit 2 ;; esac
    [ "$SCOPE" = project ] && OWNER="${OWNER:-$PROJECT}"
    set_ledger_for_scope "$SCOPE" "${OWNER:-}" || exit 2
    require_ledger || exit 2
    # THE HEART IS THE ONE WRITER OF NUMBERS (plan 126): with the home door on, the heart takes the number,
    # writes the plan and its index row and commits them in one act. No heart, no number.
    if [ "$(YMIR_HOME="$HOME_DIR" python3 "$ROOT/bin/vault/home_door.py" mode 2>/dev/null || echo off)" != off ]; then
      body="$(mktemp)"; trap 'rm -f "$body"' EXIT
      {
        printf '# Plan __N__ - %s\nowner: %s\nowner_name: %s\nStatus: open\nPriority: %s\n' "$title" "$SCOPE" "${OWNER:-$PROJECT}" "$priority"
        [ -n "$from_meeting" ] && printf 'from_meeting: %s\n' "$from_meeting"
        printf '\n**Opened %s.**\n' "$(bash "$ROOT/bin/time/sol.sh" iso --plain 2>/dev/null | cut -c1-10)"
      } > "$body"
      floor="$(board_highest)"; seed=()
      [ -f "$LEDGER/README.md" ] && seed=(--seed-file "$LEDGER/README.md")
      claimed="$(YMIR_HOME="$HOME_DIR" python3 "$ROOT/bin/vault/home_door.py" plan --ledger "${LEDGER#$HOME_DIR/}" \
        --name "__PAD__-${slug}.md" --body-file "$body" --row "| __N__ | [$title](__FILE__) | open |" \
        --floor "$((10#${floor:-0}))" ${seed[@]+"${seed[@]}"})" || { printf 'plan: FAILED — no plan was created\n' >&2; exit 1; }
      printf 'created %s\n  shelf: %s (%s)\n  number %s, taken by the heart\n' "$HOME_DIR/${claimed#*$'\t'}" "$LEDGER" "$SCOPE" "${claimed%%$'\t'*}"
      bash "$ROOT/bin/boards/plan-card-after.sh" "$HOME_DIR/${claimed#*$'\t'}" 2>/dev/null || true
      exit 0
    fi
    refuse_stale_ledger || exit 1
    if [ -n "$want" ]; then n="$((10#$want))"; else n="$(next_number)"; n="${n:-1}"; fi
    holders="$(number_holders "$n")"
    [ -z "$holders" ] || { refuse_reused_number "$n" "$holders"; exit 1; }
    pad="$(printf '%03d' "$n")"; f="$LEDGER/${pad}-${slug}.md"
    [ -e "$f" ] && { printf 'plan: %s exists\n' "$f" >&2; exit 1; }
    # noclobber: two callers on one machine can never write the same file (the second one fails here)
    if ! ( set -C
    {
      printf '# Plan %s - %s\n' "$n" "$title"
      printf 'owner: %s\nowner_name: %s\n' "$SCOPE" "${OWNER:-$PROJECT}"
      # A plan is measurable from the hour it is born (plan 298 §2.1): the header carries its state,
      # so no list has to be typed from memory later. `Status:` is the field the older readers
      # (plan-state.sh, plan-board.sh, the Nornir observer) already understand.
      printf 'Status: open\nPriority: %s\n' "$priority"
      [ -n "$from_meeting" ] && printf 'from_meeting: %s\n' "$from_meeting"
      printf '\n**Opened %s.**\n' "$(bash "$ROOT/bin/time/sol.sh" iso --plain 2>/dev/null | cut -c1-10)"
    } > "$f" ); then
      printf 'plan: FAILED — could not write %s; no plan was created\n' "$f" >&2; exit 1
    fi
    # two callers at once can pick one number under different slugs: whoever now sees a second holder backs out
    others="$(number_holders "$n" | grep -vxF -- "$(basename "$f")")"
    if [ -n "$others" ]; then
      rm -f -- "$f"   # clobber-ok: the file this call created a moment ago
      refuse_reused_number "$n" "$others"; exit 1
    fi
    # "created" is said only after the file and its index row are read back (plan 389)
    grep -qF -- "# Plan $n - $title" "$f" 2>/dev/null \
      || { printf 'plan: FAILED — %s does not hold the plan that was written; no plan was created\n' "$f" >&2; exit 1; }
    row="$(printf '| %s | [%s](%s) | open |' "$n" "$title" "$(basename "$f")")"
    { printf '%s\n' "$row" >> "$LEDGER/README.md"; } 2>/dev/null && grep -qxF -- "$row" "$LEDGER/README.md" \
      || { printf 'plan: FAILED — %s was written but its index row was not added to %s/README.md; add it by hand:\n%s\n' "$f" "$LEDGER" "$row" >&2; exit 1; }
    printf 'created %s\n  shelf: %s (%s)\n' "$f" "$LEDGER" "$SCOPE"
    # the plan's card follows it onto the board, on any seat with a road; a seat without one says so (plan 335)
    bash "$ROOT/bin/boards/plan-card-after.sh" "$f" 2>/dev/null || true ;;
  shelves)
    # Every realm and every project folder in this home, and whether each has a plans shelf.
    # Read from the folders, so it holds for any user's home and any number of projects.
    printf 'shelves{realm,project,shelf,plans}\n'
    base="$HOME_DIR/svartalfaheim"
    for r in "$base"/*/; do
      [ -d "$r" ] || continue; r="${r%/}"; rn="$(basename "$r")"
      if [ -d "$r/plans" ]; then
        printf '  "%s","-","%s","%s"\n' "$rn" "${r#$HOME_DIR/}/plans" "$(find "$r/plans" -maxdepth 1 -name '*.md' ! -name README.md | wc -l)"
      else printf '  "%s","-","none","0"\n' "$rn"; fi
      for d in "$r"/projects/*/ "$r"/workspace/*/; do
        [ -d "$d" ] || continue; d="${d%/}"
        if [ -d "$d/plans" ]; then
          printf '  "%s","%s","%s","%s"\n' "$rn" "$(basename "$d")" "${d#$HOME_DIR/}/plans" "$(find "$d/plans" -maxdepth 1 -name '*.md' ! -name README.md | wc -l)"
        else printf '  "%s","%s","none","0"\n' "$rn" "$(basename "$d")"; fi
      done
    done ;;
  from-meeting)
    set_ledger_for_scope "$SCOPE" "${OWNER:-$PROJECT}" || exit 2
    # The join, read back out of the ledger: which plans a meeting produced. It refuses
    # rather than guessing — a plan with no `from_meeting:` header is never assumed to be one.
    want="${2:-}"; [ -n "$want" ] || { printf 'plan: from-meeting needs a meeting id\n' >&2; exit 2; }
    found=0
    for p in "$LEDGER"/*.md; do
      [ -e "$p" ] || continue
      [ "$(basename "$p")" = "README.md" ] && continue
      if head -20 "$p" | grep -qE "^\**from_meeting\**\s*:\s*\`?$want\`?\s*$"; then
        printf '  "%s","%s"\n' "$want" "$(basename "$p")"
        found=$((found+1))
      fi
    done
    if [ "$found" = 0 ]; then
      printf 'plan: no plan header names meeting %s (from_meeting: %s)\n' "$want" "$want" >&2
      exit 1
    fi ;;
  *) printf 'error: unknown action %s\nhelp: plan.sh [new <slug> --title <t> [--realm R] [--project P] [--new-shelf] [--from-meeting <id>] [--number N] | list | next | shelves | from-meeting <id>]\n' "$1" >&2; exit 2 ;;
esac
