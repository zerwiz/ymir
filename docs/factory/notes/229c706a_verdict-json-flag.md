# `factory verdict --json` — a machine-readable verdict

The `verdict` verb of the factory door now takes an optional `--json` flag. With it, the door prints one JSON object
on stdout and nothing else. Without it, the output is exactly what it was before.

## Why it matters

`factory verdict` is the door that answers "did this run earn success?". Until now the only answer was a markdown
table plus a `verdict: success` / `verdict: FAIL — …` line — fine for a person reading a pane, awkward for anything
that has to decide on the answer. A caller that wanted the verdict had to either parse prose or re-derive it from
the trace itself.

The flag gives that caller a stable contract: four keys, one line, and the same exit code as before. The plain path
is untouched, so every existing caller — including the pane command that prints the table for a human — keeps
working byte for byte.

## The change

All of it lives in `src/ymir_runtime/factory.py`, inside `main`.

| Piece | What changed |
|---|---|
| `verdict` subparser | one new argument: `--json`, stored as `as_json`, `store_true`, default `False` |
| `verdict` branch of `main` | the exit code is computed once, up front; the JSON path prints one object and returns, the plain path prints the table and the verdict line as before |
| module docstring | the usage line for `verdict` ends with `[--json]` |

The verdict row itself is produced by the existing `verdict(db, smidja_id, chain)` function, which returns a
`Verdict` holding `passed`, `why` and `phases`. Nothing about that function, the `Verdict` dataclass or `table()`
changed.

### The JSON object

```json
{"smidja_id": "aaaa1111", "passed": true, "why": [], "phases": [{"seq": 1, "name": "plan", "owner": "x", "status": "success", "gates": "2/2"}]}
```

| Key | Type | Where it comes from |
|---|---|---|
| `smidja_id` | string | the positional argument, echoed back |
| `passed` | boolean | `Verdict.passed` |
| `why` | list of strings | `Verdict.why` — empty when the run earned success |
| `phases` | list of objects | `Verdict.phases`, already plain dicts with `seq`, `name`, `owner`, `status`, `gates` |
| `phases[].gates` | string | how many of that phase's gates passed, `"2/2"` — or `"—"` when the phase has none. It is a string, never a list: read it as text, do not iterate it |

The object is serialised by `json.dumps` with no `indent` and no `sort_keys`, and printed once, so it is a single
line. A missing or unreadable trace is not a special case: `verdict()` already returns a failing `Verdict` with a
reason, so the JSON path answers in the same shape with `passed: false`, a `why` such as
`no trace db at <path>`, and `phases: []`.

### The exit code

`code = 0 if result.passed else 1` is computed before the branch, and both paths return it. The flag changes the
format of the answer, never whether the run passed.

## How to use it

```bash
env PYTHONPATH=src python3 -m ymir_runtime factory verdict <smidja-id> --db <path> --json
```

Or through the engine wrapper, which ends with `exec "$PY" -m ymir_runtime "$@"` and so passes the flag through
unmodified:

```bash
bin/engine/ymir-engine.sh factory verdict <smidja-id> --db <path> --json | python3 -m json.tool
```

Drop the flag and the table comes back.

## Verification

The new class `VerdictDoor` in `src/ymir_runtime/tests/test_factory.py` covers it, using the module's existing
`trace()` fixture and its `GREEN` phase list, and capturing stdout with `contextlib.redirect_stdout`.

| Test | What it pins |
|---|---|
| `test_json_is_one_object_with_the_four_keys_for_a_passing_run` | exit 0, exactly one line, exactly the four keys, phases in `GREEN` order with the five expected keys each |
| `test_json_says_why_a_run_did_not_earn_success_and_exits_one` | a failed gate gives exit 1, `passed: false`, and the reason in `why` |
| `test_json_over_no_trace_still_speaks_json_and_exits_one` | the JSON path never depends on a printable table — a missing db still answers in JSON with exit 1 |
| `test_without_the_flag_the_table_and_the_line_are_unchanged` | the plain output equals `verdict(...).table()` plus `verdict: success` — no drift |
| `test_without_the_flag_a_failed_run_keeps_its_table_and_exits_one` | the failing plain path keeps its table and its closing FAIL line, exit 1 |

Run them with the errand's own command:

```bash
env PYTHONPATH=src python3 -m unittest ymir_runtime.tests.test_factory
```

The suite is at 22 tests and passes.

## The record

The plan this change was built from sits beside it at `docs/factory/specs/229c706a_verdict-json-flag.md`. Both files
are the factory's own record of the errand; no fix note or feature page was written.

## CHANGE LOG

- **2026-12-10** — written by the run's documenter. The same day, the `gates` contract was corrected: the JSON example
  and the key table say a string (`"2/2"` or `"—"`), never a list, matching `factory.py`. Source: the judge's item 6.
