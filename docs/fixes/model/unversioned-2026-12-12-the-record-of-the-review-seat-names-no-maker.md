## model · unversioned · 2026-12-12 — the record of the review seat names no maker

### Why

CI's `PR identity ward` refused the head of this pull request. The refusal was true and narrow: the body's prose
named a harness and a model maker, and a body is public the moment it is opened (RULES/53, RULES/04). The branch's
change was not at fault — `bin/model/agent-model.sh` pairs `YMIR_<AGENT>_MODEL` with `YMIR_<AGENT>_HARNESS`, and the
test proves both directions — but a red gate is a red gate, and nothing merges past one.

### What changed

- The pull request body now states the same facts in the words the ward allows: the hand-written override on the
  heart names a model and a harness for the per-PR judge, and the resolver pairs the two. Every maker name and every
  model tier moved out of the prose; the commands and the code spans are unchanged.
- No file in the branch changed. `bin/gates/guards/pr-identity-guard.sh` on the repository: `pr-identity-guard: OK`.

### Test

`bash bin/gates/guards/pr-identity-guard.sh 1101` — a local judgement of the same title and body the CI ward reads,
which is the whole of what the ward decides.

**Why a new head:** a pull request's checks answer to its head sha, and the ward's failure on the old sha stays in the
rollup next to the new success. The seal road reads every row of that rollup. This commit gives the clean body a head
whose checks are only its own.

### Files

- `docs/fixes/model/unversioned-2026-12-12-the-record-of-the-review-seat-names-no-maker.md`
