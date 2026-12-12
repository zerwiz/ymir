#!/usr/bin/env bash
# test_lessons_guard.sh — the judge's recurring items are caught before the push (2026-12-10).
#
# A scratch repository with a base commit and a branch that adds, one at a time, each fault a judge raised that day:
# a model id as a default (#1028), a new four-digit port (#1029), an appended dated section (#1025), a section after
# the CHANGE LOG. Each must be refused; a waiver, a test file, an existing port and old history must not be.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
G="$ROOT/bin/gates/guards/lessons-guard.sh"
fail=0
t() { if [ "$1" = "$2" ]; then echo "PASS: $3"; else echo "FAIL: $3 (want=$1 got=$2)"; fail=1; fi; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_CONFIG_GLOBAL=/dev/null
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT
r="$d/repo"; mkdir -p "$r/src" "$r/docs" "$r/tests"
cd "$r" || exit 1
git init -q -b main .
printf 'WELL_PORT = 8494\n' >src/old.py
printf '# Doc\n\nbody\n\n## 2026-11-01 — an old appended section\n\nold\n\n## CHANGE LOG\n\n- 2026-11-01 — written.\n' >docs/old.md
git add -A && git commit -qm base
git branch base
run() { bash "$G" --base base 2>/dev/null; }
case_on() {  # <file> <content> — a branch commit adding one thing
  git checkout -q -B case base; mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >>"$1"; git add -A; git commit -qm case
}

case_on src/agents.py 'FALLBACK = os.environ.get("FALLBACK_MODEL", "openrouter/nvidia/nemotron-3-ultra:free")'
run >/dev/null; t 1 "$?" "a model id passed as an env default is refused (RULES/07-A)"
case_on src/agents.py 'FALLBACK = os.environ.get("FALLBACK_MODEL", "opencode-go/deepseek-v4.1-flash")  # allow-model-literal: a documented sample'
run >/dev/null; t 0 "$?" "a waived model literal passes"
case_on tests/test_agents.py 'MODEL = "opencode-go/deepseek-v4.1-flash"'
run >/dev/null; t 0 "$?" "a model literal in a test is a fixture, not a default"
case_on src/api.py 'DEFAULT_PORT = 8325'
run >/dev/null; t 1 "$?" "a new four-digit port is refused (RULES/07-C)"
case_on src/api.py 'DEFAULT_PORT = 24817'
run >/dev/null; t 0 "$?" "a five-digit port passes"
case_on src/api.py 'port = os.environ.get("WELL_PORT", "8494")  # the existing port, referenced'
run >/dev/null; t 0 "$?" "an existing port named on the base is not new"
case_on docs/new.md "$(printf '# New\n\nbody\n\n## 2026-12-10 — appended\n\nmore\n\n## CHANGE LOG\n\n- 2026-12-10 — written.')"
run >/dev/null; t 1 "$?" "a new appended dated section is refused (RULES/06)"
case_on docs/old.md "$(printf '\n## 2026-12-10 — after the log\n\nlate')"
out="$(run)"; rc=$?
t 1 "$rc" "a section added after the CHANGE LOG is refused (RULES/06)"
t yes "$(printf '%s' "$out" | grep -q '"fold-note","docs/old.md","5"' && echo yes || echo no)" "the file's old appended section is a note, not a refusal"
# a note that QUOTES a page in a four-backtick fence: its ``` lines and its "## CHANGE LOG" are code, not headings
case_on docs/quote.md "$(printf '# Quote\n\nbody\n\n````\n```\n## not a heading\n```\n\n## CHANGE LOG\n\n- a quoted entry\n````\n\n## The fix\n\nmore\n\n## CHANGE LOG\n\n- 2026-12-12 — written.')"
run >/dev/null; t 0 "$?" "a CHANGE LOG quoted inside a fence does not make the sections after it late"
git checkout -q -B case base; sed -i 's/^body$/body, edited/' docs/old.md; git commit -qam touch
run >/dev/null; t 0 "$?" "touching a file with old history passes (the note is the judge's to weigh)"
case_on src/api.py 'DEFAULT_PORT = 8325'; git checkout -q base
bash "$G" --base base --head case >/dev/null 2>&1; t 1 "$?" "--head judges another ref from a checkout of the base"
run >/dev/null; t 0 "$?" "an empty branch is clean"
exit $fail
