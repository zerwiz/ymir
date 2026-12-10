# Plan — add `--json` to `factory verdict`

## The ask

`python3 -m ymir_runtime factory verdict <id> --db <db> --json` must print **one** JSON object on stdout with the keys
`smidja_id` (string), `passed` (boolean), `why` (list of strings) and `phases` (the phase rows the verdict already
builds), and nothing else. Without the flag the output stays exactly as it is today. The exit code stays 0 when the run
earned success and 1 when it did not, either way.

Two files change: `src/ymir_runtime/factory.py` and `src/ymir_runtime/tests/test_factory.py`.

## What exists today

| Piece | Where | What it does |
|---|---|---|
| `Verdict` dataclass | `src/ymir_runtime/factory.py:207` | holds `passed`, `why`, `phases`; `table()` renders the markdown table |
| `verdict(db, smidja_id, chain)` | `src/ymir_runtime/factory.py:228` | reads the trace read-only and returns a `Verdict`; fails by default |
| `verdict` subparser | `src/ymir_runtime/factory.py:520-523` | `smidja_id`, `--db`, `--chain` |
| `verdict` branch of `main` | `src/ymir_runtime/factory.py:528-532` | prints the table, then the verdict line, returns 0/1 |

Two facts decide the shape of the change:

- `Verdict` carries **no** `smidja_id`. `main` already has it as `args.smidja_id`, so the JSON key is filled from the
  argument. Do not add a field to the dataclass — `run()`, `_open_pr()` and `_tell()` all consume it and the errand
  puts them out of scope.
- `phases` is already a list of plain dicts (`seq`, `name`, `owner`, `status`, `gates`), so it serialises as-is. No
  conversion step is needed.

`json` is already imported at the top of the module (`src/ymir_runtime/factory.py:25`); no new imports in the source.

## Change 1 — the flag, `src/ymir_runtime/factory.py`

Add one line after line 523, inside the `verdict` parser block:

```python
    judge.add_argument("--json", dest="as_json", action="store_true",
                       help="print one JSON object instead of the table")
```

`dest="as_json"` keeps the branch reading plainly (`args.json` also works, but pick one and stay with it). The flag is
optional and defaults to `False`, so every existing caller is untouched.

## Change 2 — the branch, `src/ymir_runtime/factory.py:528-532`

Replace those five lines with:

```python
    if args.verb == "verdict":
        result = verdict(args.db or default_db(environ), args.smidja_id, args.chain)
        code = 0 if result.passed else 1
        if args.as_json:
            print(json.dumps({"smidja_id": args.smidja_id, "passed": result.passed,
                              "why": result.why, "phases": result.phases}))
            return code
        print(result.table())
        print("verdict: success" if result.passed else "verdict: FAIL — " + "; ".join(result.why))
        return code
```

Rules for this edit:

- **JSON mode prints one line and nothing else.** No table, no `verdict: …` line, no logging. `json.dumps` with no
  `indent` and no `sort_keys` keeps it a single line; one `print` emits it.
- **The plain path is byte-identical to today.** Same two `print` calls, same order, same wording, same `—` em dash.
  The only diff there is `return 0 if … else 1` becoming `return code` with the same value.
- **The exit code is computed before the branch**, so both paths return the same 0/1 for the same run.

## Change 3 — keep the door's own usage true, `src/ymir_runtime/factory.py:16`

Extend the module docstring's usage line by one token:

```
    python3 -m ymir_runtime factory verdict <smidja-id> [--db <path>] [--chain sdlc] [--json]
```

## Tests — `src/ymir_runtime/tests/test_factory.py`

Add `import contextlib` and `import io` beside the existing `import json` (line 7). Add a new class after `Judgement`,
reusing the module's `trace()` fixture and its `GREEN` phase list.

```python
class VerdictJson(unittest.TestCase):
    """The machine answer: one object, four keys, the same exit code as the table."""

    def go(self, extra=(), **trace_kwargs):
        with tempfile.TemporaryDirectory() as tmp:
            db = trace(Path(tmp) / "s.db", **trace_kwargs)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = factory.main(["verdict", "aaaa1111", "--db", str(db), *extra], env={})
        return code, out.getvalue()

    def test_a_passing_run_is_one_object_with_the_four_keys(self):
        code, out = self.go(["--json"])
        self.assertEqual(code, 0)
        self.assertEqual(len(out.strip().splitlines()), 1, "one JSON object and nothing else")
        payload = json.loads(out)
        self.assertEqual(set(payload), {"smidja_id", "passed", "why", "phases"})
        self.assertEqual(payload["smidja_id"], "aaaa1111")
        self.assertIs(payload["passed"], True)
        self.assertEqual(payload["why"], [])
        self.assertEqual(len(payload["phases"]), len(GREEN))
        self.assertEqual(set(payload["phases"][0]), {"seq", "name", "owner", "status", "gates"})
        self.assertEqual(payload["phases"][0]["name"], "plan")

    def test_a_failing_run_exits_1_and_says_why(self):
        code, out = self.go(["--json"], gates=[("build", "diff_matches_claims", 0)])
        self.assertEqual(code, 1)
        payload = json.loads(out)
        self.assertIs(payload["passed"], False)
        self.assertIn("gate diff_matches_claims failed in phase build", payload["why"])

    def test_a_missing_trace_answers_in_json_too(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = factory.main(["verdict", "nope", "--db", "/nonexistent/s.db", "--json"], env={})
        self.assertEqual(code, 1)
        payload = json.loads(out)
        self.assertIs(payload["passed"], False)
        self.assertEqual(payload["why"], ["no trace db at /nonexistent/s.db"])
        self.assertEqual(payload["phases"], [])

    def test_without_the_flag_the_output_is_unchanged(self):
        code, out = self.go()
        self.assertEqual(code, 0)
        self.assertIn("| # | phase | owner | status | gates |", out)
        self.assertIn("verdict: success", out)
        self.assertNotIn('"smidja_id"', out)
        code, out = self.go(gates=[("build", "diff_matches_claims", 0)])
        self.assertEqual(code, 1)
        self.assertIn("verdict: FAIL — gate diff_matches_claims failed in phase build", out)
```

Why these four: one proves the passing shape, one proves a failing run keeps exit 1 and carries its reason, one proves
the JSON path never depends on the table being printable (a missing db), and one pins today's plain output so the new
flag cannot drift it.

## How to verify

1. Baseline first, before editing, so you know the fixture is healthy:

   ```
   env PYTHONPATH=src python3 -m unittest ymir_runtime.tests.test_factory
   ```

   It passes today with 17 tests; after the change it must pass with 21.

2. Run the same command after the edit — it is the errand's own test command and must be the last thing you run.

3. Against a real trace, by hand, if one is at hand:

   ```
   env PYTHONPATH=src python3 -m ymir_runtime factory verdict <id> --db <path> --json | python3 -m json.tool
   env PYTHONPATH=src python3 -m ymir_runtime factory verdict <id> --db <path>; echo "exit=$?"
   ```

   The first must pretty-print one object with the four keys; the second must look exactly as before, with the same
   exit code.

4. Nothing else needs a shell change: `bin/engine/ymir-engine.sh` ends with `exec "$PY" -m ymir_runtime "$@"`, so the
   flag flows through the door unmodified. Do not edit the door.

## Out of scope

- `Verdict`, `verdict()`, `table()`, `run()`, `_open_pr()`, `choose()`, `run_env()` — untouched.
- Any other verb, any other file, the table format, the plain-text wording.
- No fix note or feature page outside the factory's own records: this errand's spec and write-up under
  `docs/factory/` are its record.

## Risks worth a second look in review

- A stray `print` in JSON mode would break a machine consumer; the single-line assertion in the first test is the ward.
- Returning a literal `0` from the JSON path would silently drop the failing exit code; `code` is computed before the
  branch precisely so both paths share it, and the second test proves it.

## CHANGE LOG

- **2026-12-10** — written by the run's planner, before the code existed. Unchanged since: the plan it committed is
  the plan it built.
