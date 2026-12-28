## factory · unversioned · 2026-12-10 — the proof names the road, and discovery finds its test

### Why

The errand added a proof document that names the road which seated it and says the trace is the record, with one
unittest beside it that reads the document and asserts it is not empty. The document itself is four lines and needed no
decision.

The test's collection did. `unittest discover` collects only files matching its pattern, and that pattern defaults to
`test*.py` — the name the errand fixed, `road_test.py`, does not match it. A folder holding only that file reports
`NO TESTS RAN` and exits `5` on Python 3.12.3, so the errand's own test command would have failed even though the test
was correct. Renaming the file was not available (the errand names it) and neither was changing the command (the errand
fixes it), so a two-line discovery shim, `test_road.py`, imports the test class and lets the fixed command run it.

### Files

- `docs/factory/proof/road.md` — the paragraph: which road seated the errand, and that the trace is the record.
- `docs/factory/proof/road_test.py` — `RoadDocumentTest`, which reads `road.md` beside itself (not relative to the
  working directory) and asserts the text is not empty.
- `docs/factory/proof/test_road.py` — the discovery shim that imports `RoadDocumentTest`, so the fixed command collects
  it under the `test*.py` default pattern.

### What was built

An empty document fails and a written one passes: with `road.md` blanked the command exits `1`, and with the paragraph
restored it exits `0` and reports `Ran 1 test`. Run it from the repository root:

```bash
python3 -m unittest discover -s docs/factory/proof -q
```

No gate, schedule or session store was wired to the proof; the errand asked for one document and one test that reads
it.
