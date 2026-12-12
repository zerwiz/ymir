# The terminal-word set is written once, in all four places that ask it

**Date:** 2026-12-12 · **Component:** agents · **Serves:** the judge's two items on pull request #1120 (gather-20261212-202605),
raised by the rework of `unversioned-a-false-done-is-the-arm-s-verdict-so-the-sweep-does-not-.md`

## What was wrong

That change taught `closed_claim()` that a record whose last status word is `false-done` is closed, so the liveness sweep
would stop overwriting the arm's own corrected verdict with a vaguer `failed: [liveness]`. It taught only two of the four
places that ask the same question:

| place | asks | before |
|---|---|---|
| `closed_claim()` | may this record be judged at all? | learned `false-done` |
| `judge()` | print `SKIP`, or judge it? | still `done\|failed\|needs-decision\|paused` |
| `correct()` | may the claim be overwritten? | learned `false-done` |
| the `archive` loop | may a closed record move? | `needs-decision\|paused` only |

So `eindri-liveness.sh check <id>` — the road the arm actually takes on one record — still judged a `false-done` record,
printed a DEAD row and exited 3 over a verdict the arm had already settled. And the archive, which could now see such a
record as closed, would have moved it out of the state dir while the helm still owed it a rework.

## The change

- **One list.** `TERMINAL_WORDS="done failed needs-decision paused false-done"` is declared once, beside `closed_claim()`.
  `closed_claim()`, `judge()`, `correct()` and the archive loop all read it through `is_terminal_claim()`; none of the
  four carries its own copy any more.
- **A subset, named and guarded.** `WAITING_WORDS="needs-decision paused false-done"` holds the words that are closed but
  not finished — a record with an open hand on it. A check at load time fails the run if a word reaches `WAITING_WORDS`
  that `TERMINAL_WORDS` does not hold, so the two lists cannot drift apart unseen.
- **No fork on the hot path.** The predicates take the status line itself and strip it with parameter expansion
  (`${1%%:*}`) rather than `$(...)`: a pass walks ~410 records and the test budgets 600 forks. The first draft of this
  fix used command substitution and the test caught it at 1,379 forks.
- **`false-done` is KEPT by `archive`, on purpose.** It is the arm's verdict that a claim was false, written so the helm
  will rework or re-dispatch the errand: closed, not finished, exactly like `needs-decision` and `paused`, which the
  archive already leaves alone. When the helm has acted, the record's next word closes it and the archive may take it.

## Measured

Real records on this box show the fault the first fix did not reach: `state/pr-zerwiz--ymir-1000-review.status`,
`-1001-review.status` and `-1044-review.status` each end `failed: [liveness] … (status claimed: false-done: …)` — the arm's
word, appended over by the sweep. After this change a record whose last word is `false-done` is `SKIP`, corrected nothing.

## Proof

`bash bin/agents/tests/test_liveness_sweep_closed.sh` → 16 ok, and the two assertions the judge asked for:

- `check falsedone1` prints `"falsedone1","SKIP"` and exits 0 (before: a DEAD row and exit 3).
- an old `false-done` record with a 40-day-old status file survives `archive --days 14` and stays in the state dir, beside
  the `needs-decision` one that already stayed.

The pass forks about 75 (budget 600). `bash bin/gates/guards.sh --base origin/main` → 3 changed paths judged, the one
finding INHERITED from main (a `lessons-guard.sh` help line), nothing on a file this push touches.
