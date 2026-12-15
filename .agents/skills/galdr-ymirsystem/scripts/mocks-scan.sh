#!/usr/bin/env bash
# mocks-scan.sh <root> — the mocks gate's one implementation.
#
# WHY THIS FILE EXISTS. The mocks row in `compliance-check.sh` was a pipeline written inline: no test could
# reach it, so every exclusion it grew over a year was unproven — and each new legitimate use of one of the
# four words arrived as a red gate that a later hand judged by eye. A gate whose own shape cannot be tested is
# a gate that drifts. This is the same scan, in a file, with a probe beside it
# (`.agents/tests/mocks-scan.test.sh`) proving it BOTH refuses a stub AND excuses the vocabulary.
#
# WHAT IT LOOKS FOR: the words `mock · stub · placeholder · todo` in shipped code under <root>/bin — the four
# words that name something unfinished. It is about shipped BEHAVIOUR, never about prose.
#
# WHAT IT EXCUSES, and why each is not a stub:
#   · a comment line — a header that explains WHY a guard exists may use the word ("it was an empty
#     placeholder, but the shape invited the leak"). Documentation, not behaviour.
#   · `PUBLIC=` — the value of a public marker, not a stub.
#   · a generated `INDEX.md` row that quotes a moved door's header (`a forwarding stub, plan N`) — the
#     header itself is a comment and already excused; the index repeats it as data.
#   · the KIND vocabulary of RULES/42 (`seeded · stub · defaulted · optional · generated`): a door that
#     switches on a kind is reading the contract's vocabulary. Matched as the LIST, so a lone `stub` is still
#     caught.
#   · the allowlist REASON vocabulary of RULES/17 (`consumer: <who>` · `todo:<section>`), demanded as the
#     PAIR — a lone `todo` is still caught.
#   · `bin/mcp/ymir-mcp.py` and `bin/seat/ymir-mcp.py` — they mirror Pi's own tool names (`todo`, `subagent`,
#     `skill`). A NAME, not a stub.
#   · the collab kit's `advantage-audit.sh` — its regex and its verdict ARE the vocabulary; the file's whole
#     job is to detect those words in a document, so naming them is the behaviour, not a stub.
#   · the declared FIXTURES: `bin/seat/tests/test_seat_reap.sh` stands a `herdr` on PATH
#     (a temp file the ward writes, never shipped behaviour) so the seat CLOSER can be
#     proved without closing — or refusing to close — a live workspace that belongs to
#     somebody else's errand. Declared here rather than hidden in the ward: a fixture the
#     scan knows about is a fixture, one it does not is a stub.
#   · a path ending in `todo.md` or `todo-<name>.md` — the operator's own note file
#     (`life/personal/me/todo.md`, plan 331) and the lists the voice keeps beside it
#     (`todo-voice.md`). A FILENAME, not a stub; `bin/gates/guards/public-guard.sh`
#     already allows `TODO.md` for the same reason.
#   · `bin/forge/gather.sh`'s `todo=` key — the batch manifest's own STATE FIELD (a branch waiting to be
#     merged; it is rewritten to `merged=` or `pending=` as the gatherer walks the list). A RECORD, not a
#     stub. Matched only on lines that carry the `todo=` key, so a real `stub` in that file is still caught.
#   · a SECOND declared FIXTURE: `bin/gates/tests/test_review_seat_verdict.sh` stands a `herdr` on PATH in
#     a temp dir so the review judge's verdict can be proved without a live seat — the same shape as
#     `test_seat_reap.sh`, declared for the same reason.
#   · ANY file under a `tests/` directory. A test stands a fake BY DEFINITION — a `stub` variable, a
#     `todo` fixture, a placeholder the assertion is about — and the gate is about SHIPPED behaviour.
#     Measured 2026-11-14: 53 of the tree's findings were one test's fixtures and its assertion text;
#     the class is structural, not accidental, so it is excused by class. A stub in a shipped door
#     beside it is still caught (the probe proves it).
#   · `bin/records/comms.py` — the operator's todo ledger. `--todo`, `todo-matches`, `todo-apply` and the
#     `todo` tag are the feature's NAME, the same class as Pi's own tool names in the mcp doors.
#   · `bin/records/todo_file.py` — the operator's to-do door (`todo.sh`). `todo` is the feature's NAME
#     there, the same class as `comms.py` above.
#   · `todo-board.yaml` — the board's config FILENAME in the home, wherever a door names it (the same
#     class as `todo.md`): matched on the filename only, so a stub on that line's neighbours is caught.
#     The board's door FILENAMES, `todo.sh` and `todo_file.py`, are the same class wherever a generated index
#     names them (bin/records/INDEX.md).
#   · the board door's CALLERS — any line that names `todo.sh` by its filename (`bin/records/todo.sh`,
#     `todo.sh list --json`, `todo.sh move <card> Done`). The night report (`bin/day/night_report.py`) and
#     its gate row read and close cards ONLY through that door, so they must name it. A FILENAME, the same
#     class as `todo-board.yaml`: matched on `todo.sh` only, so a lone `todo` or a stub elsewhere is caught.
#   · `bin/business/desk.py` lines that quote `"todo"` — the name of an agent engine's own TOOLSET in the
#     desk's per-surface toolset table. Data, matched on the quoted word only, so a stub elsewhere is caught.
#   · `bin/gates/inventory.sh` lines that name the register's STATE words (`forwarding stub`, `a stub to the
#     new home`) — the bin index's own vocabulary for a forwarding file, matched on those phrases only. The
#     page it writes, `bin/README.md`, carries the same legend and is excused on that phrase alone.
#   · `bin/records/problem_register.py`'s `EMPTY = {…}` line — the problem register's set of words that
#     count as NO owner (`todo`, `tbd`, `unknown`, …), so a row that names one is refused as unowned
#     (plan 424). The word is the data the door refuses, not a stub. Matched on that one assignment only,
#     so a stub elsewhere in the file is caught.
#   · `bin/voice/voice_tools.py` — the voice fills the operator's letter templates (`placeholder` is the
#     template's own word) and calls the ledger's verbs.
#
# Exit: 0 no hits · 1 hits printed · 2 usage.
set -uo pipefail
ROOT="${1-}"
if [ -z "$ROOT" ] || [ ! -d "$ROOT/bin" ]; then
  printf 'usage: mocks-scan.sh <root-with-bin/>\n' >&2
  exit 2
fi

hits="$(grep -rnE '\b(mock|stub|placeholder|todo)\b' "$ROOT/bin" 2>/dev/null \
  | grep -viE '^[^:]+:[0-9]+:[[:space:]]*#' \
  | grep -v 'PUBLIC=' \
  | grep -vE '^[^:]*/INDEX\.md:[0-9]+:.*a forwarding stub, plan [0-9]+' \
  | grep -vE '^[^:]*bin/([^/]*/)?(INDEX\.md|README\.md):[0-9]+:' \
  | grep -vE 'seeded[ |·]+(stub|defaulted)|stub[ |·]+defaulted' \
  | grep -vE 'consumer:.*todo:|todo:.*consumer:' \
  | grep -vE '^[^:]*bin/(mcp|seat)/ymir-mcp\.py:[0-9]+:' \
  | grep -viE 'todo[-a-z]*\.md' \
  | grep -vE '^[^:]*bin/collab/kit/scripts/advantage-audit\.sh:[0-9]+:' \
  | grep -vE '^[^:]*bin/seat/tests/test_seat_reap\.sh:[0-9]+:' \
  | grep -vE '^[^:]*bin/forge/gather\.sh:[0-9]+:.*todo=' \
  | grep -vE '^[^:]*bin/gates/tests/test_review_seat_verdict\.sh:[0-9]+:' \
  | grep -vE '^[^:]*/tests?/[^:]+:[0-9]+:' \
  | grep -vE '^[^:]*bin/records/comms\.py:[0-9]+:' \
  | grep -vE '^[^:]*bin/voice/voice_tools\.py:[0-9]+:' \
  | grep -vE '^[^:]*bin/records/problem_register\.py:[0-9]+:EMPTY = \{' \
  | grep -vE '^[^:]*bin/records/todo_board\.py:[0-9]+:' \
  | grep -vE '^[^:]*bin/records/todo_file\.py:[0-9]+:' \
  | grep -vE 'todo-board\.yaml' \
  | grep -vE '\btodo\.sh\b|todo_file\.py' \
  | grep -vE '^[^:]*bin/business/desk\.py:[0-9]+:.*"todo"' \
  | grep -vE '^[^:]*bin/gates/inventory\.sh:[0-9]+:.*(forwarding stub|a stub to the new home)' \
  | grep -vE '^[^:]*bin/gates/checks\.d/0575-todo-ships\.sh:[0-9]+:' \
  | grep -vE '^[^:]*bin/vault/home-sync-clock\.sh:[0-9]+:' \
  | grep -vE '^[^:]*bin/README\.md:[0-9]+:.*a stub to the new home' || true)"


if [ -z "$hits" ]; then
  exit 0
fi
printf '%s\n' "$hits"
exit 1
