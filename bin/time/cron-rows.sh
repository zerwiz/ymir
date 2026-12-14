#!/usr/bin/env bash
# cron-rows.sh — every job the tree ships is scheduled in the home, or declined there by name.
#
# The home's config/cron.yaml REPLACES the shipped schedule, so a row that ships only in the example runs on a
# fresh install and nowhere else: built, and wired to nothing. This door compares the two.
#
#   cron-rows.sh check [--strict]     name every shipped row the home neither schedules nor declines
#   cron-rows.sh seat [--dry-run]     append those rows to the home's schedule, as shipped
#
# DECLINE a row in the home's cron.yaml with its command and a reason:
#   # declined: bin/records/example.sh sweep — this house does not run it
# A row that is only COMMENTED OUT is not declined: `check` names it, and `seat` leaves it alone.
#
# Matching: the same script and the same arguments. Role gate, time and extra arguments are the home's to choose.
#
# Env: YMIR_CRON_SHIPPED (the shipped file) · YMIR_CRON_FILE (the home's schedule)
# Exit: 0 nothing owed (or no home schedule to judge) · 1 check found rows owed · 2 usage or unreadable.
#
# card:
#   id: cron-rows
#   does: name and seat the shipped Nornir rows a home neither schedules nor declines
#   when: a shipped job never runs; a cron row is missing from the home schedule; scheduled nowhere
#   run: bin/time/cron-rows.sh check
#   effect: read, write
#   test: bin/time/tests/test_cron_rows.sh
#   reason: nornir-cron-start.sh reads the home schedule whole and nothing compared it with what ships
# end card
set -uo pipefail
case "${1-}" in -h|--help|'') sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; [ -n "${1-}" ] && exit 0; exit 2 ;; esac
ROOT="$(CDPATH='' cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
SHIPPED="${YMIR_CRON_SHIPPED:-$ROOT/.agents/config/cron.yaml.example}"
MINE="${YMIR_CRON_FILE:-}"
if [ -z "$MINE" ]; then
  # shellcheck source=/dev/null
  . "$ROOT/bin/vault/hoard-lib.sh"
  _h=""; ymir_home_root _h 2>/dev/null || _h=""
  [ -n "$_h" ] && MINE="$_h/config/cron.yaml"
fi
exec python3 -I - "$SHIPPED" "$MINE" "$@" <<'PY'
import datetime, os, re, sys

shipped_path, home_path, verb, *flags = sys.argv[1:]
if verb not in ("check", "seat") or any(f not in ("--strict", "--dry-run") for f in flags):
    print("usage: cron-rows.sh check [--strict] | seat [--dry-run]", file=sys.stderr)
    sys.exit(2)

SCRIPT = re.compile(r"(?:^|\s)((?:bin|systems)/[A-Za-z0-9_./-]+\.sh)(?=\s|$)")
STOP = re.compile(r"\|\||&&|[|;<>]")
SHAPE = re.compile(r"^(@[a-z,]+\s+)*((Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z,A-Z]*\s+)?(@\S+|\d\d:\d\d)\s")


def command(text):
    """(script, argument tuple) of a schedule line's command, or None."""
    found = SCRIPT.search(text)
    if not found:
        return None
    return found.group(1), tuple(STOP.split(text[found.end():])[0].split())


def rows(lines):
    for line in lines:
        line = line.strip()
        if line and not line.startswith("#"):
            found = command(line)
            if found:
                yield line, found


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read().splitlines()


if not os.path.isfile(shipped_path):
    print(f"cron-rows: the shipped schedule is unreadable: {shipped_path}", file=sys.stderr)
    sys.exit(2)
if not home_path or not os.path.isfile(home_path):
    print("cron-rows: no home schedule on this machine — the shipped one runs, nothing to judge")
    sys.exit(0)

shipped, mine = list(rows(read(shipped_path))), read(home_path)
distinct = {}
for _, (script, args) in shipped:
    distinct.setdefault(script, set()).update(args)


def satisfies(want, have):
    script, args = want
    other, given = have
    return script == other and set(args) <= set(given) and set(given) & distinct[script] == set(args)


scheduled = [found for _, found in rows(mine)]
declined, commented = [], []
for line in mine:
    body = line.strip()
    if not body.startswith("#"):
        continue
    body = body.lstrip("#").strip()
    if body.startswith("declined:"):
        name, _, reason = body[len("declined:"):].partition(" — ")
        found = command(name.strip())
        if found and reason.strip():
            declined.append(found)
    elif SHAPE.match(body):
        found = command(body)
        if found:
            commented.append(found)

owed, seen = [], set()
for line, want in shipped:
    if want in seen:
        continue
    seen.add(want)
    if not any(satisfies(want, have) for have in scheduled + declined):
        owed.append((line, want, any(satisfies(want, have) for have in commented)))

if verb == "check":
    print(f"cron-rows[{len(owed)}]{{command,state}}:")
    for _, (script, args), off in owed:
        state = "commented out, not declined" if off else "not in the home schedule"
        print(f'  "{" ".join((script, *args))}","{state}"')
    if owed:
        print("help: bin/time/cron-rows.sh seat — or decline by name in the home's cron.yaml: "
              "# declined: <command> — <why>")
    sys.exit(1 if owed else 0)

new = [line for line, _, off in owed if not off]
for _, (script, args), off in owed:
    if off:
        print(f"cron-rows: left alone (commented out in your schedule): {' '.join((script, *args))}")
if not new:
    print("cron-rows: nothing to seat")
    sys.exit(0)
for line in new:
    print(("would seat: " if "--dry-run" in flags else "seated: ") + line)
if "--dry-run" not in flags:
    with open(home_path, "a", encoding="utf-8") as handle:
        handle.write(f"\n# — SEATED {datetime.date.today()} by bin/time/cron-rows.sh: jobs that ship and were scheduled "
                     "nowhere. Move the time or the role freely; to stop one, write `# declined: <command> — <why>`.\n")
        handle.write("\n".join(new) + "\n")
PY
