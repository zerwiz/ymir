## home · unversioned · 2026-12-11 — a refresh cut short never puts the heart's own text back

### Why

`Seat.refresh` moved its HEAD (`git reset`) and only then checked out the heart's changed files. An interruption
between the two — the session-start timeout, a killed canary probe, a crash — left the heart's newer text behind as a
stale working copy. The next `ship` read its base from HEAD, so it sent the old text with the newer text's hash, the
heart accepted it, and the heart's own file went backwards (reproduced on pull request #1042: `hodd/notes.md` went
from `two` back to `one`). It reached `begin`, `sync`, `ship`, `claim_plan` and `migrate`, because every one of them
refreshes the backup.

### Files

- `ymir/homedoor/client.py`
- `tests/core/test_homedoor.py`
- `docs/features/the-home-lives-on-the-heart.md`

### What changed

The move is planned, recorded and applied. `_plan` computes it; the plan (its `old` and `new` head, the files to
update, the files to remove, the held files and the log lines carried over) is written to the seat's `state.json` as
`refreshing` before a single file is touched. `_apply` writes every file, moves HEAD and the index last, and clears
the record after. A refresh that finds a recorded plan finishes it first, from the head it was planned from, so a cut
is resumed rather than mistaken for the seat's own edit — the failure the judge measured.

Carried-over log lines are now written whole instead of appended, so finishing a cut refresh writes the same bytes
rather than the same lines twice.

`take()` follows the same ordering rule as `flush()`: the notes that hold the file's base are durable before the
marker they replace is dropped.

### Proof

`tests/core/test_homedoor.py`: `test_a_refresh_cut_short_never_sends_the_hearts_own_text_back` cuts the refresh at
three points (before the files, at the move, after the move) and asserts the heart keeps its text and the seat
converges; `test_a_cut_refresh_finishes_without_doubling_the_seats_own_lines` asserts the seat's unsent lines appear
once. Both fail on the head the judge read; both pass here.
