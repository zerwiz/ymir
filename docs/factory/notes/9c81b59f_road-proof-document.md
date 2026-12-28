# The proof folder names its road

A new `docs/factory/proof/` folder now holds one short document, `road.md`, that names the road which seated this
errand — the factory road: planned in `docs/factory/specs/`, built on its own branch, with the trace left behind as
it went. The document's point is one sentence: the road keeps no separate account of the work, the trace the run
wrote is the record, and the trace is what the verdict reads.

Beside it sits a unittest that reads that document and asserts its text is not empty, so the proof cannot quietly
become a blank file. A third, smaller file exists only so the errand's fixed test command actually runs the test.

## Why it matters

The errand fixed two things that disagree. It named the test file `road_test.py`, and it fixed the command as
`python3 -m unittest discover -s docs/factory/proof -q`. But `unittest discover` collects only files matching its
pattern, and that pattern defaults to `test*.py` — `road_test.py` does not match it. A folder holding only that file
reports `NO TESTS RAN` and exits `5`. The errand's own command would have failed even though the test was correct.

Neither fix was available: renaming the file was not allowed (the errand names it), and changing the command was not
either (the errand fixes it). So a two-line shim, `test_road.py`, imports the test class and lets the given command
collect it. That is the only decision in the change a reader might otherwise think was arbitrary.

## The files

| Path | What it is |
|---|---|
| `docs/factory/proof/road.md` | one heading and one paragraph: which road seated the errand, and that the trace is the record |
| `docs/factory/proof/road_test.py` | `RoadDocumentTest.test_road_document_is_not_empty` — asserts `road.md` exists and its stripped text is truthy |
| `docs/factory/proof/test_road.py` | discovery shim: imports `RoadDocumentTest` so the `test*.py` default pattern collects it |
| `docs/factory/specs/9c81b59f_road-proof-document.md` | the plan for the errand, including the discovery-pattern finding |
| `docs/fixes/smidja/unversioned-2026-12-10-the-proof-names-the-road.md` | the fix note the delivery contract requires |

The proof files are new; `bin/gates/guards/fixes-guard.sh` is also modified so paths under `docs/factory/*` map to the `smidja` component.

### How the test finds the document

`road_test.py` resolves `road.md` from the module's own location, not from the working directory:

```python
road = Path(__file__).resolve().with_name("road.md")
```

so the test passes whether it is run from the repository root or from anywhere else. Both assertions carry a
message: one for a missing file, one for an empty one, so a red run says which of the two broke.

`import road_test` inside `test_road.py` resolves because discovery puts the start directory
(`docs/factory/proof`) on `sys.path` before importing the modules it finds there. No `__init__.py` is needed and
none was added.

## How to verify

Run from the repository root:

```bash
python3 -m unittest discover -s docs/factory/proof -q
```

Expected: `Ran 1 test`, `OK`, exit `0`. Check the exit status, not the words.

To prove the test is really live, blank the document and re-run:

```bash
cp docs/factory/proof/road.md /tmp/road.md.keep
: > docs/factory/proof/road.md
python3 -m unittest discover -s docs/factory/proof -q; echo "expect non-zero: $?"
cp /tmp/road.md.keep docs/factory/proof/road.md
python3 -m unittest discover -s docs/factory/proof -q; echo "expect zero: $?"
rm -f /tmp/road.md.keep
```

If the blank run exits `0`, the shim is not collecting the test.

## What it does not do

The proof is not wired into a gate, a schedule or the session store. It is one document and one test that reads it.
Nothing user-facing changed, so there is no `docs/features/` page.

## CHANGE LOG

- **2026-12-10** — factory run 9c81b59f: the run notes for the road proof document were added.
