#!/usr/bin/env bash

# A GENERATED FILE MUST BE A FUNCTION OF CONTENT ALONE (0.1.94/0.1.95/0.1.97 — three
# reproducibility bugs, all ordering or collation). LC_ALL=C pins the collation of git's
# output, of `sort`, and of grep's character classes; under a UTF-8 locale the same tree
# rendered a different register, which is why CI kept calling a current file stale.

# card:
#   id: capability-find
#   does: search the capability cards by intent and keep the register
#   when: is there already a tool for this; find a capability; which script does this job
#   run: bin/gates/capabilities.sh find "<words>"
#   effect: read
#   test: bin/gates/tests/test_capability_cards.sh
#   mcp: ymir_capability
# end card
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'capabilities.sh — search the capability cards by intent and keep the register.'; exit 0 ;; esac; fi
export LC_ALL=C
# capabilities.sh — THE register: what Ymir can do, and the door a caller should use.
#
# WHY (2026-10-01): *"an agent with no tool for a job goes and grabs a random script"*, and of 390
# doors **207** are named where an agent reads them and **185** are exercised by a test — while
# NOTHING maps a JOB to a DOOR. This is the map, and it is GENERATED from what exists, so it
# cannot drift from the tree the way a hand-written register did (twice, in one evening).
#
#   bin/gates/capabilities.sh            # write .agents/assets/agents/capabilities.md
#   bin/gates/capabilities.sh --check    # fail when the register is stale or a card is malformed (wired into ci-verify)
#   bin/gates/capabilities.sh find "<words>"        # the capability cards, searched by intent
#   bin/gates/capabilities.sh cards|audit|before-write <path>   # see bin/gates/capability_cards.py
set -uo pipefail

# Walk UP until we find the repo, rather than assuming one level. `bin/gates/capabilities.sh` and
# `bin/gates/capabilities.sh` BOTH have to work, and the difference is depth — a fixed `..`
# made the nested copy resolve ROOT to `bin/`, so it looked for `bin/*.sh` inside `bin/`,
# found nothing, and rendered a 2-row register over a 400-door house. Nesting must not be able
# to blind the index. (2026-10-04)
_root() {
  local d; d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [ "$d" != "/" ]; do
    [ -d "$d/.pi" ] && [ -d "$d/RULES" ] && { printf '%s' "$d"; return 0; }
    d="$(dirname "$d")"
  done
  printf '%s' "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
}
CODE="$(_root)"          # the cards engine and schema are THIS door's, never the judged repository's
ROOT="$CODE"
# --root DIR: judge another checkout, reading its cards while the engine stays in this tree.
_args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2-}"; shift 2 ;;
    --root=*) ROOT="${1#--root=}"; shift ;;
    *) _args+=("$1"); shift ;;
  esac
done
set -- "${_args[@]+"${_args[@]}"}"
cd "$ROOT" || exit 2
# THE CARDS (plan 385): the same door answers "what already does this job?". The card verbs are read
# live from the scripts, so they run before any of the register's own work.
case "${1:-}" in
  find|cards|audit|before-write) YMIR_CARDS_ROOT="$ROOT" exec python3 "$CODE/bin/gates/capability_cards.py" "$@" ;;
  --check) YMIR_CARDS_ROOT="$ROOT" python3 "$CODE/bin/gates/capability_cards.py" check || exit 1 ;;
esac
OUT=".agents/assets/agents/capabilities.md"
MODE="${1:-write}"

# The live signals, taken from the surfaces themselves — never asserted.
#
# The door counts TRACKED files, not whatever is lying in the directory. `find bin`
# counted a colleague's untracked scratch door, so a clean main read STALE on a
# working tree and a well-meaning `generate` would have committed a register
# describing files nobody else has — which is worse than stale, exactly as the
# comment below says about undercounting. Inventory has always counted tracked
# files; this now matches it, and falls back to `find` outside a git tree.
if git -c safe.directory='*' rev-parse --git-dir >/dev/null 2>&1; then
  # THE GATE FRAGMENTS ARE NOT DOORS (plan 295 fix S1): bin/gates/checks.d/ holds one file per gate,
  # and they are counted by the DOOR that sources them — ci-verify.sh — so that adding a gate never
  # moves this number and never rewrites this register.
  shells=$(git -c safe.directory='*' ls-files 'bin/*.sh' 'bin/*.py' | grep -v '^bin/gates/checks.d/' | wc -l | tr -d ' ')
else
  shells=$(find bin \( -name '*.sh' -o -name '*.py' \) -not -path '*/.git/*' -not -path 'bin/gates/checks.d/*' 2>/dev/null | wc -l | tr -d ' ')
fi
pys=$(find src/ymir_runtime -name '*.py' 2>/dev/null | wc -l | tr -d ' ')
skills=$(git -c safe.directory='*' ls-files '.agents/skills/*/SKILL.md' | cut -d/ -f3 | LC_ALL=C sort -u | wc -l | tr -d ' ')
# Enumerate the extension tree the way PI enumerates it (Rule 13 §3): a direct `.ts`,
# or a directory whose entry point is `index.ts`. A flat glob of `*.ts` stopped seeing
# ro/, constellation/ and skuld-branch-supervision/ the moment they became folders,
# and the register silently UNDERCOUNTED by eight tools — which is worse than being
# stale, because a stale register fails a gate and a wrong one does not.
tools=$(find .pi/shared/extensions -type f -name '*.ts' -not -name '*.test.ts' 2>/dev/null \
          | xargs -r grep -hoE 'pi\.registerTool\(\{|name: "[a-z_]+"' 2>/dev/null \
          | grep -oE '"[a-z_]+"' | tr -d '"' | sort -u | wc -l | tr -d ' ')

# Resolved ONCE, from TRACKED files only, for the same reason as bin/gates/inventory.sh: a
# verdict computed from the working tree is a verdict about THIS MACHINE. The untracked
# skill directory `.agents/skills/skillopt-staging/` exists here and not in git, and it
# alone flipped `named=no` to `named=yes` for test_paths and test_grants — so CI read a
# different register than the machine that generated it, and correctly called it stale.
# file <TAB> verdict, read out of the inventory's TOON rows (quoted fields).
INVENTORY_MAP="$(mktemp)"; trap 'rm -f "$INVENTORY_MAP"' EXIT
# THE REGISTER IS A TREE (plan 211): bin/README.md is a front door of FOLDERS now, and the
# rows live in bin/INDEX.md and bin/<folder>/INDEX.md. Reading only the front door would find
# no rows at all and report every door untested — the same blindness, one level up.
if compgen -G "bin/INDEX.md" >/dev/null || compgen -G "bin/*/INDEX.md" >/dev/null; then
  python3 - bin/INDEX.md bin/*/INDEX.md >"$INVENTORY_MAP" <<'PYVERDICT'
import csv, sys
for path in sys.argv[1:]:
  try:
    handle = open(path)
  except OSError:
    continue
  for row in csv.reader(handle):
    if len(row) < 4:
        continue
    # Rows are INDENTED, so csv hands back '  "a2a-serve.sh"' — which ends with a quote, not
    # with ".sh". An unguarded endswith() therefore matched NOTHING and every door read as
    # untested: 178 false "undecided" rows from one missing strip(). Strip first, ask second.
    name = row[0].strip().strip('"')
    if name.endswith((".sh", ".py")):
        print(f"{name}\t{row[3].strip().strip(chr(34))}")
PYVERDICT
fi

NAMING_FILES=$(git -c safe.directory='*' ls-files '.agents/skills/*/SKILL.md' '.agents/skills/*/assets/*.md' AGENTS.md | tr '\n' ' ')
# ONE BLOB, NOT ONE GREP PER FILE (2026-12-06). The loops below asked `grep -qlF name file` for every door
# against every naming file (and every module against every test file): ~1,000 doors × hundreds of files is
# hundreds of thousands of processes per run, ~500 a second for minutes on every proof of main. The same
# question asked once of the files joined (each ended by a newline, so no match spans two files) gives the
# same verdict with one grep per door.
NAMING_BLOB="$(mktemp)"
for _nf in $NAMING_FILES; do [ -f "$_nf" ] && { cat "$_nf"; printf '\n'; }; done >"$NAMING_BLOB" 2>/dev/null

# TRACKED, once. A verdict read out of the working tree is a verdict about THIS MACHINE:
# `__pycache__/test_grants.cpython-314.pyc` CONTAINS the string 'test_grants', so a local
# run of the suite made `tested=yes` for a module whose tracked tests never mention it —
# and CI, which has no bytecode, read `no` and correctly called the register stale.
# Compiled artefacts are not evidence. Everything a verdict rests on must be in the commit.
AGENT_TEST_FILES=$(git -c safe.directory='*' ls-files '.agents/tests/*' | tr '\n' ' ')
PY_TEST_FILES=$(git -c safe.directory='*' ls-files 'src/ymir_runtime/tests/*' | tr '\n' ' ')
PY_TEST_BLOB="$(mktemp)"
for _tf in $PY_TEST_FILES; do [ -f "$_tf" ] && { cat "$_tf"; printf '\n'; }; done >"$PY_TEST_BLOB" 2>/dev/null

# An empty tracked list is not a normal state — it means git refused the listing (CI
# checkouts are often owned by another user) and every verdict below would silently
# become `no`. Say so, once, loudly.
if [ -z "${AGENT_TEST_FILES:-}" ]; then
  echo "capabilities: git ls-files returned NOTHING — verdicts would all read 'no'." >&2
  echo "  (on CI this is usually git's dubious-ownership refusal; safe.directory is set, so check git works here)" >&2
fi

FRAGDIR=".agents/assets/agents/capabilities"
FRAG_TMP="$(mktemp -d)"; trap 'rm -rf "$FRAG_TMP" "$INVENTORY_MAP" "$NAMING_BLOB" "$PY_TEST_BLOB"' EXIT
FRAG_SUM="$FRAG_TMP/.summary"
FRAG_STAMP="$(date -u +%Y-%m-%d)"

frag_row() {  # <folder> <row-line>
  local d="$FRAG_TMP/$1.md"
  [ -f "$d" ] || printf '# `bin/%s/` — the capabilities of this folder\n\n**Generated by `bin/gates/capabilities.sh`. Do not hand-edit.** One row per door: what it does, whether anything exercises it, and what to do with it.\n\n| door | the job | verdict | tech decision |\n|---|---|---|---|\n\n## CHANGE LOG\n\n- **generated $FRAG_STAMP** — rows for this folder, from the tree, by bin/gates/capabilities.sh.\n' "$1" > "$d"
  printf '%s\n' "$2" >> "$d"
}

emit() {
# The heredoc is QUOTED. Unquoted, its own ``` fence and inline backticks paired ACROSS lines, so
# bash ran the register's own text as a command substitution ("capabilities[5]surface:: command not
# found" on stderr for years), leaving an EMPTY block in the written file — and under CI's `bash -e`
# it could end the script before its verdict, reporting a current register as a failed gate.
# Nothing inside expands now; every value the header needs is printed by the printf below.
cat <<'EOM'
# What Ymir can do — the capability register

**GENERATED by `bin/gates/capabilities.sh`. Do not hand-edit: run it, and commit the result.**
`bin/gates/capabilities.sh --check` fails when this file and the tree disagree.

**The law this exists to enforce:** *if a job is not a row here, no agent may improvise a script
for it* — an unlisted job is an **open row**, not a new `bin/whatever.sh`. That is the answer to
the register becoming a to-do list twice, and to 390 doors with no name for the work.

## 1 · The doors, by the job they serve

EOM

# NO COUNTS AND NO DATE ON THIS PAGE (2026-11-06). Both made it change without a change:
# every added door moved `shell doors`, and every new DAY moved the stamp — so two branches
# cut on either side of midnight, or on either side of one new door, rewrote this file and
# collided. The counts are in the fragments that hold the rows; this page is the map, and a
# map changes when a folder appears, not when a door does.
printf 'surfaces[4]{surface,where}:\n  "shell doors","bin/<folder>/INDEX.md — one row per door, with its verdict"\n  "runtime modules","§1b below — src/ymir_runtime/*.py"\n  "skills",".agents/skills/* — named in the fragment that owns the job"\n  "Pi extension tools","§2 below — the shared registration lib"\n\n'

printf '**The rows live in the tree.** Each folder of `bin/` has its own fragment under\n`.agents/assets/agents/capabilities/`, generated in the same run, so a change in one folder\nrewrites one file instead of colliding with every other branch (plan 211).\n\n'
# READDIR ORDER IS NOT AN ORDER. `for f in bin/*.sh` yields whatever the filesystem
# returns first — ext4 hashes it, overlayfs in CI does not — so two machines built the
# SAME register with the SAME rows in a DIFFERENT order, and the staleness check (rightly)
# called it stale. Sorting makes the register a function of CONTENT alone.
# A TEMPLATE IS CONTENT, NOT A DOOR. `bin/collab/kit/` holds the collaboration kit — fifteen files
# COPIED into other repositories (the gates, hooks and tools a repository is given). Registering them
# here claimed Ymir runs them and, worse, invited the register to "move or retire" a shipped template
# (Rule 11) — every row read `keep (a human or a cron row must run it)` about a file Ymir never runs.
# They are indexed by bin/README.md as what they are; the capacity register answers "what can Ymir do".
#
# A GATE FILE IS A FRAGMENT OF ONE DOOR (plan 295 fix S1). `bin/gates/checks.d/` holds one file per
# gate that `bin/gates/ci-verify.sh` sources; they are lines of that door, not doors a caller can
# look up, and registering them would make adding a gate rewrite this register — so two branches
# adding two gates would meet again in a generated file, which is the fault the split removes.
for f in $(find bin -name '*.sh' -not -path '*/.git/*' -not -path 'bin/collab/kit/*' -not -path 'bin/gates/checks.d/*' 2>/dev/null | LC_ALL=C sort); do
  n=$(basename "$f")
  case "$n" in inventory.sh|capabilities.sh|queue.sh|update-notes.sh|verify-seat.sh) continue ;; esac
  # the first sentence of its own header is the job, from the door itself
  # TRUNCATE ON A CHARACTER BOUNDARY (2026-12-15): under the LC_ALL=C set above, `cut -c` counts BYTES and
  # split a multibyte character in a door header — the fragment carried invalid UTF-8 and every reader that
  # decoded the register (lessons-guard, the judge) crashed on it. 72 BYTES, then drop any incomplete tail.
  job=$(sed -n '2,12p' "$f" | grep -m1 -E '^#' | sed 's/^# \{0,1\}//' | cut -b1-72 | iconv -c -f UTF-8 -t UTF-8 2>/dev/null || true)
  [ -z "$job" ] && job="(no header line)"
  # `tested` is NOT recomputed here. Two generators each deciding the same question is how one
  # register reported 188 doors tested while the other reported 115 and declared 64
  # "undecided" — a disagreement dressed as a fact. bin/gates/inventory.sh OWNS the verdict; this
  # register reads it, and owns only what inventory cannot know: whether a SKILL names it.
  # USED, not merely tested. The inventory's `wired` means something CALLS this file, which is
  # use by definition — the house's two honest answers (name it, or move it) only apply to a
  # file that nothing exercises and nothing names. A door called by another door is alive.
  tested=no
  grep -qE "^${n}$(printf "\t")(tested|wired)$" "$INVENTORY_MAP" 2>/dev/null && tested=yes
  named=no
  grep -qF -- "$n" "$NAMING_BLOB" 2>/dev/null && named=yes
  v="uncalled"; [ "$tested" = yes ] && v="tested"; [ "$named" = yes ] && v="${v}+named"
  d="keep (a human or a cron row must run it)"
  [ "$tested" = no ] && [ "$named" = no ] && d="**decide** — unnamed and untested: move it to src/ or hodd/reference/ (Rule 11), never delete"
  # ONE FOLDER, ONE FRAGMENT (plan 211): a hand adding a door in bin/collab/ rewrites
  # bin/collab/INDEX.md and capabilities/collab.md, and no other hand touches either.
  case "$f" in
    bin/*/*) _folder="$(printf '%s' "${f#bin/}" | cut -d/ -f1)" ;;
    *) _folder="root" ;;
  esac
  frag_row "$_folder" "$(printf '| %s | %s | %s | %s |' "$n" "$job" "$v" "$d")"
  printf '%s\t%s\n' "$_folder" "$v" >> "$FRAG_SUM"
done

# NO PER-FOLDER DOOR COUNT ON THIS PAGE (2026-11-06). A count changes whenever a door is
# added ANYWHERE, so every branch rewrote this file and every pair of branches collided —
# the very collision the fragments exist to end. The count belongs in the fragment that
# holds the rows; this page lists the folders and their indexes, and nothing else.
printf 'capability_folders[%s]{folder,index}:\n' "$(awk -F'\t' '{print $1}' "$FRAG_SUM" | sort -u | wc -l | tr -d ' ')"
for _fold in $(awk -F'\t' '{print $1}' "$FRAG_SUM" | sort -u); do
  printf '  "%s",".agents/assets/agents/capabilities/%s.md"\n' "$_fold" "$_fold"
done
printf '\n## 1b · The engine — src/ymir_runtime/*.py (the part a bin-only register skipped)\n\n'
printf '| module | what it owns | tested | reachable from a door |\n|---|---|---|---|\n'
for f in $(find src/ymir_runtime -name '*.py' ! -name '__init__.py' | LC_ALL=C sort); do
  m=$(basename "$f" .py)
  # the first docstring line is what the module says it owns — read, not asserted
  owns=$(python3 - "$f" <<'PYD' 2>/dev/null || true
import ast,sys
try:
    t=ast.parse(open(sys.argv[1]).read())
    d=ast.get_docstring(t) or ""
    print(" ".join(d.strip().splitlines()[:1])[:70] if d else "(no docstring)")
except Exception:
    print("(unreadable)")
PYD
)
  # The inventory's map covers bin/ and the backend shelf; it does NOT list runtime modules,
  # so pointing this lookup at it reported every module untested (16 rows, all `no`, while
  # src/ymir_runtime/tests/ holds 21 files). A python module is tested when a python test
  # names it — that question belongs to the python tests, not to the shell door index.
  # A TEST FILE IS THE TEST. The lookup asked only whether some OTHER test names this module,
  # so the eleven `test_*.py` files were reported untested — the eleven files whose entire
  # job is to test. Ask the cheap question first: is this file itself a test?
  tested=no
  case "$f" in
    */test_*.py|*/*_test.py|*/tests/*) tested=yes ;;
  esac
  if [ "$tested" = no ]; then
    grep -qF -- "$m" "$PY_TEST_BLOB" 2>/dev/null && tested=yes
  fi
  reach=no;   grep -qlr "ymir_runtime" bin/ 2>/dev/null && reach="yes (bin/ imports the engine)"
  printf '| `%s` | %s | %s | %s |\n' "$m" "$owns" "$tested" "$reach"
done

# THE INSIDE OF A HEREDOC IS NOT A SCRIPT. This block used to run a command
# substitution INSIDE an unquoted heredoc, whose escaping of backticks is then re-parsed
# by the outer shell — bash answered `bad substitution: no closing "\`"` on line 178 and
# the whole capability register could not be generated, so `capabilities --check` failed
# forever and CI could not pass (measured 2026-10-24, PR 423's failing gates job).
# Compute the list here, in real code, and interpolate the result.
ext_tools="$(grep -rhoE 'name: "[a-z_]+"' .pi/shared/extensions/ymirhome.ts 2>/dev/null \
  | grep -oE '"[a-z_]+"' | tr -d '"' | sort -u | while read -r t; do printf -- '- `%s`\n' "$t"; done)"

printf "\n## 2 · The extension's own tools (registered once, by the door)\n\n%s\n" "$ext_tools"
cat <<'EOM'

## 2 · The extension's own tools (registered once, by the door)



**One tool, ONE registration.** Another extension imports the shared lib; it never re-registers
a tool another already registers (plan 66 Part 8, register §12).

## 3 · The uncovered jobs — where a new script would otherwise appear

Anything **uncalled** in §1 is a job with no door an agent can find. Two honest answers, never a
third:
1. **it is a real capability** → add a row here with its door and its tech decision, or
2. **it is retired** → move the file to `hodd/reference/` and say why (Rule 11).

## 4 · The rule for new work

```
one_capability[4]{rule,means}:
  "one name","a capability has ONE name and ONE door; two doors is a bug the seat check names"
  "thin doors","the door calls bin/ so a human and a cron row run the same thing"
  "state before content","a door may be 1 line; anything with parsing or state moves to src/"
  "no unlisted scripts","a new bin/*.sh needs a row here, or it does not ship"
```

## CHANGE LOG

- Generated by `bin/gates/capabilities.sh` on every run; the rows above are the tree's, so the history is git's. The heading is written here so the review judge's change-log rule and the staleness check agree (2026-11-20).
EOM
}

TMP="$(mktemp)"
# The header is an UNQUOTED heredoc, so its own body is interpreted and a few of its lines
# exit non-zero ("capabilities[5]surface:: command not found" — visible on stderr for years).
# Under CI's `bash -e` that made THIS LINE the last one to run: the script died here and
# never reached its own verdict, so a CURRENT register reported as a FAILED gate. So do not
# inherit the incidental status — assert the postcondition instead: a register was written,
# and it has rows. (Quoting the heredoc is the proper fix and is still owed.)
emit > "$TMP" || true
if [ ! -s "$TMP" ]; then
  echo "capabilities: emit produced NOTHING — the register cannot be built" >&2
  rm -f "$TMP"; exit 1
fi
if [ "$MODE" = "--check" ]; then
  # BUILT, NOT VERSIONED (plan 243 part A, 2026-11-11): the register left git, so there is no
  # committed copy to diff. The SOURCE is judged instead — the register must render from the
  # tracked tree (checked just above: an empty render is a refusal). A stale local copy is
  # rebuilt by the reader, never blamed on the pusher.
  if ! git -C "$ROOT" ls-files --error-unmatch "$OUT" >/dev/null 2>&1; then
    echo "capabilities --check: built, not versioned — the register renders from the tree ($(grep -c '^  "' "$TMP" || true) folder rows)"
    rm -f "$TMP"; exit 0
  fi
  if [ ! -f "$OUT" ] || ! diff -q "$OUT" "$TMP" >/dev/null 2>&1; then
    echo "capabilities --check: $OUT is STALE — run bin/gates/capabilities.sh" >&2
    echo "capabilities_check[2]{diff,first_lines}:" >&2
    diff "$OUT" "$TMP" 2>/dev/null | head -12 | sed "s/^/  /" >&2 || true
    echo "  (if the diff is only counts or verdicts, the cause is usually an input CI does not have — a vault file, an untracked skill, a .pyc)" >&2
    rm -f "$TMP"; exit 1
  fi
  echo "capabilities --check: current ($(grep -c '^| ' "$OUT") door rows)"
  rm -f "$TMP"; exit 0
fi
mkdir -p "$(dirname "$OUT")" "$FRAGDIR"
# prune a fragment whose folder is gone — a stale fragment is a row about a folder that no
# longer exists, which is the rot this register exists to prevent.
for _old in "$FRAGDIR"/*.md; do
  [ -e "$_old" ] || continue
  _b="$(basename "$_old" .md)"
  [ -f "$FRAG_TMP/$_b.md" ] || rm -f "$_old"
done
for _f in "$FRAG_TMP"/*.md; do
  [ -e "$_f" ] || continue
  cp "$_f" "$FRAGDIR/$(basename "$_f")"
done
cp "$TMP" "$OUT"; rm -f "$TMP"
echo "wrote $OUT + $(ls -1 "$FRAGDIR"/*.md 2>/dev/null | wc -l | tr -d ' ') fragment(s) — $(grep -c '^  "' "$OUT" || true) folder row(s)"
