# Plan — the proof folder names its road

**Errand:** add `docs/factory/proof/road.md` (one short paragraph naming which road seated the errand, saying the
trace is the record) and `docs/factory/proof/road_test.py` beside it (a unittest that reads `road.md` and asserts its
text is not empty).

**Done means:** `python3 -m unittest discover -s docs/factory/proof -q` exits 0 and `docs/factory/proof/road.md`
exists in the tree.

## The one thing that can sink this errand

`unittest discover` collects only files matching its pattern, and that pattern defaults to `test*.py`. The file the
errand names — `road_test.py` — does **not** match it. Verified on this machine (Python 3.12.3) in a throwaway tree:

```
$ python3 -m unittest discover -s sub -q      # sub/ holds only road_test.py
Ran 0 tests in 0.000s
NO TESTS RAN
EXIT=5
```

So an honest implementation of only the two named files **fails the errand's own test command** — not because the
test is wrong, but because nothing ran. The smallest repair that keeps both the filename and the command exactly as
the errand states them is a two-line discovery shim, `docs/factory/proof/test_road.py`, that imports the test class.
Verified working:

```
$ python3 -m unittest discover -s sub -q      # sub/ holds road_test.py + test_road.py
Ran 1 test in 0.000s
OK
EXIT=0
```

Do **not** rename `road_test.py` to `test_road.py` instead, and do **not** change the command to add `-p '*_test.py'`:
the errand fixes both, and a later gate will look for `road_test.py` by name. Build all three files.

## Files to add

| Path | Why |
|---|---|
| `docs/factory/proof/road.md` | the paragraph the errand asks for |
| `docs/factory/proof/road_test.py` | the unittest the errand asks for, under the exact name |
| `docs/factory/proof/test_road.py` | discovery shim, so the errand's fixed command actually collects `road_test.py` |
| `docs/fixes/smidja/unversioned-<YYYY-MM-DD>-the-proof-names-the-road.md` | one fix note, required by the delivery contract |

The proof files are new; `bin/gates/guards/fixes-guard.sh` is also modified so paths under `docs/factory/*` map to the `smidja` component. The directory `docs/factory/proof/` does not exist yet; `mkdir -p` it.

## `docs/factory/proof/road.md`

One heading and one short paragraph. Keep it agnostic: no machine, seat, operator, address or path — the repository is
public and the first law applies even to a four-line proof.

```markdown
# The road that seated this errand

This errand was seated by the factory road: the smithy took it as an errand, planned it in `docs/factory/specs/`,
built it on its own branch and left the trace behind as it went. The road keeps no separate account of the work — the
trace the run wrote is the record, and the trace is what the verdict reads.
```

That is the whole document, followed by one `## CHANGE LOG` section recording when and from which source the file
was added (RULES/06 — a new document carries its own history).

## `docs/factory/proof/road_test.py`

Reads the document that sits beside the module (never a path relative to the working directory, so the test passes
from the repo root and from anywhere else), then asserts the text is not empty.

```python
"""The road document exists and says something."""

import unittest
from pathlib import Path


class RoadDocumentTest(unittest.TestCase):
    """The proof's own document is never blank."""

    def test_road_document_is_not_empty(self):
        road = Path(__file__).resolve().with_name("road.md")
        self.assertTrue(road.is_file(), f"road.md is missing beside {__file__}")
        self.assertTrue(road.read_text(encoding="utf-8").strip(), "road.md is empty")
```

Both assertions carry a message so a red run says which of the two things broke.

## `docs/factory/proof/test_road.py`

Two lines and a docstring that explains itself, so nobody later deletes it as dead code.

```python
"""Discovery shim: `unittest discover` collects only `test*.py`, so the test the errand names
(`road_test.py`) is imported here to be collected."""

from road_test import RoadDocumentTest  # noqa: F401  imported so discovery collects it
```

`import road_test` resolves because discovery puts the start directory (`docs/factory/proof`) on `sys.path` before it
imports the modules it finds there. No `__init__.py` is needed and none should be added.

## Fix note

Follow the shape of the notes already in `docs/fixes/smidja/`: first line
`## smidja · unversioned · <date> — the proof names the road`, then `### Why`, `### Files` (all three added paths),
and `### What was built`. Record in `### Why` the discovery-pattern fact from the top of this plan — that is the only
decision in the change that a reader could otherwise think was arbitrary. No AI attribution anywhere.

## Verification

Run from the repository root:

```bash
python3 -m unittest discover -s docs/factory/proof -q
```

Expected: `Ran 1 test`, `OK`, exit `0`. Check the exit status, not the words.

Prove the test is really live, then put the document back:

```bash
cp docs/factory/proof/road.md /tmp/road.md.keep
: > docs/factory/proof/road.md
python3 -m unittest discover -s docs/factory/proof -q; echo "expect non-zero: $?"
cp /tmp/road.md.keep docs/factory/proof/road.md
python3 -m unittest discover -s docs/factory/proof -q; echo "expect zero: $?"
rm -f /tmp/road.md.keep
```

If the blank-document run exits 0, the shim is not collecting the test — stop and fix that before going further.

Then confirm the tree:

```bash
git status --short
```

`__pycache__/` and `*.pyc` are already ignored (`.gitignore` lines 108–109), so a test run leaves no noise. Stage only
the four named paths; never `git add -A`.

## Delivery

Branch `eindri/factory-road-proof2` is the worktree. Commit the files and this plan together, open the pull request,
and leave the merge to the operator. Stage named paths only:

```bash
git add docs/factory/proof/road.md docs/factory/proof/road_test.py docs/factory/proof/test_road.py \
        docs/fixes/smidja/<the-fix-note>.md docs/factory/specs/9c81b59f_road-proof-document.md
```

No `docs/features/` page: nothing user-facing changed, and no existing behaviour moved.

## Out of scope

Do not wire this proof into a gate, a schedule or the session store, and do not touch `docs/factory/README.md`. The
errand asks for one document and one test that reads it; anything more is a different errand.

## CHANGE LOG

- **2026-12-10** — written for errand `9c81b59f`: the two named files plus the discovery shim the fixed test command
  requires.
