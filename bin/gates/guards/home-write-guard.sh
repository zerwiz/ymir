#!/usr/bin/env bash
# home-write-guard.sh — the private home refuses a commit written outside its doors (plan 442).
#
# The home has many writers and two kinds of content (the record and runtime state). This ward is
# seated in $YMIR_HOME/.git/hooks/{pre-commit,commit-msg} by `hoard-guard.sh --install` and
# `bin/vault/home-sync.sh setup`:
#
#   --staged                     pre-commit: every staged path is in the write registry (no retired
#                                path is added), and a tracked file is not deleted (Rule 11)
#   --message-file <file>        commit-msg: the commit carries a door stamp (Door-Id/Door-Seat from
#                                the heart's door, Home-Sync from home-sync.sh, Home-Clock from the
#                                clock, Home-Backup from Eir). A direct `git commit` has none and is
#                                refused, naming the owner of every staged path.
#
# Exit 0 clean · 1 refused · 2 usage.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
REGISTRY="$ROOT/bin/vault/home-writers.yaml"
MODE="staged"; MSG_FILE=""; REPO=""
while [ $# -gt 0 ]; do
  case "$1" in
    --staged) MODE="staged"; shift ;;
    --message-file) MODE="message"; MSG_FILE="${2:-}"; shift 2 ;;
    --repo) REPO="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'home-write-guard: unknown argument %s\n' "$1" >&2; exit 2 ;;
  esac
done

# Where the home is: --repo, else the git tree this hook runs in when it looks like the home,
# else YMIR_HOME, else the one resolver.
if [ -z "$REPO" ]; then
  _top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -n "$_top" ] && [ -d "$_top/hodd" ]; then REPO="$_top"; fi
fi
if [ -z "$REPO" ]; then
  if [ -z "${YMIR_HOME:-}" ]; then
    for f in "$ROOT/bin/vault/hoard-lib.sh" "$SCRIPT_DIR/../../vault/hoard-lib.sh"; do
      [ -r "$f" ] && . "$f" && break
    done
    ymir_home_root YMIR_HOME 2>/dev/null || true
  fi
  REPO="${YMIR_HOME:-}"
fi
[ -n "$REPO" ] || { printf 'home-write-guard: no home resolved (YMIR_HOME)\n' >&2; exit 2; }
git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || exit 0

case "$MODE" in
  staged)
    # Rule 11 — a tracked file is never deleted by a bare removal (a rename is a move, -M keeps it out of D).
    deleted="$(git -C "$REPO" diff --cached -M --diff-filter=D --name-only 2>/dev/null)"
    if [ -n "$deleted" ] && [ -z "${YMIR_ALLOW_DELETE:-}" ]; then
      printf 'home-write-guard: BLOCKED — a tracked file is never deleted (Rule 11); retire it by moving:\n' >&2
      printf '%s\n' "$deleted" | sed 's/^/  /' >&2
      exit 1
    fi
    python3 - "$REPO" "$REGISTRY" <<'PY' || exit 1
import fnmatch, subprocess, sys
repo, registry = sys.argv[1:3]
staged = subprocess.run(["git", "-C", repo, "diff", "--cached", "--name-only", "--diff-filter=ACMR"],
                        capture_output=True, text=True).stdout.splitlines()
if not staged:
    sys.exit(0)
owners = []
for line in open(registry, encoding="utf-8"):
    line = line.rstrip("\n")
    if line.startswith("  - glob:"):
        owners.append([line.split(":", 1)[1].strip().strip('"'), "", False])
    elif owners and line.startswith("    owner:"):
        owners[-1][1] = line.split(":", 1)[1].strip().strip('"')
    elif owners and line.startswith("    retired:"):
        owners[-1][2] = line.split(":", 1)[1].strip().lower() == "true"
def lookup(path):
    for glob, owner, retired in owners:
        if fnmatch.fnmatchcase(path, glob):
            return owner, retired
    return None
bad = []
def logical(path):
    # the 2026-12-17 home reorg: private-hodd/ is tracked where the law still calls the shelf hodd/
    return "hodd/" + path[len("private-hodd/"):] if path.startswith("private-hodd/") else path

for path in staged:
    found = lookup(logical(path))
    if found is not None and found[1]:
        bad.append((path, found[0]))
if bad:
    print("home-write-guard: BLOCKED — these paths are retired (plan 442):", file=sys.stderr)
    for path, why in bad:
        print(f"  {path} — {why}", file=sys.stderr)
    sys.exit(1)
PY
    exit 0 ;;
  message)
    [ -n "$MSG_FILE" ] && [ -r "$MSG_FILE" ] || exit 0
    # A merge commit or a revert carries git's own message; it is not a hand edit.
    if first="$(head -n1 "$MSG_FILE" 2>/dev/null)"; then
      case "$first" in
        Merge*|merge:*|Revert*) exit 0 ;;
      esac
    fi
    if grep -Eq '^(Door-Id|Door-Seat|Home-Sync|Home-Clock|Home-Backup):' "$MSG_FILE" 2>/dev/null; then
      exit 0
    fi
    staged="$(git -C "$REPO" diff --cached --name-only --diff-filter=ACMR 2>/dev/null)"
    [ -n "$staged" ] || exit 0
    printf 'home-write-guard: BLOCKED — this commit was written outside the home door (plan 442).\n' >&2
    python3 - "$REGISTRY" "$staged" <<'PY' >&2 || true
import fnmatch, sys
registry, staged = sys.argv[1], sys.argv[2].splitlines()
owners = []
for line in open(registry, encoding="utf-8"):
    line = line.rstrip("\n")
    if line.startswith("  - glob:"):
        owners.append([line.split(":", 1)[1].strip().strip('"'), ""])
    elif owners and line.startswith("    owner:"):
        owners[-1][1] = line.split(":", 1)[1].strip().strip('"')
def logical(path):
    return "hodd/" + path[len("private-hodd/"):] if path.startswith("private-hodd/") else path

for path in staged:
    owner = next((o for g, o in owners if fnmatch.fnmatchcase(logical(path), g)),
                 "not in the write registry — add its owner to bin/vault/home-writers.yaml")
    print(f"  {path} — owner: {owner}")
PY
    printf 'help: write through `bin/vault/home-sync.sh ship "<msg>" <path>` (or home_door.py); the door stamps the commit.\n' >&2
    exit 1 ;;
esac
