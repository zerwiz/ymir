# One `begin` asks git once, not once per file

## Fault

A box watch alert on a seat: 918 new processes a second, the clock service at 105 % of a core, "keeps
starting `home_door.py begin` (x338 seen)". It read as 338 runs of `begin`.

## Cause

It was one `begin`. `ymir/homedoor/client.py` asked git about each file in its own process: blob at the
heart's head, hash of the working file, blob at the old head, attributes. The seat held 2358 files that
are only on it, so one `begin` started 9439 git processes in the planning step alone. A child that has
not yet started git still shows its parent's command line, which is what the watch counted.
The same shape was in collecting the logs (one `check-attr` per changed file) and in a refresh (one
`checkout` per file). The ward's header was also read by a new process for every request to the heart.

## Change

- `ymir/homedoor/common.py`: `Repo.blobs`, `file_hashes`, `attrs`, `contents`, `cleaned_all` each answer
  for many files with one git process.
- `ymir/homedoor/client.py`: the plan, the journal queue, the log collection and the checkout use them.
  Only paths that could be a log are asked about. The ward's header is read once per process.

On the seat that raised the alert, the planning step went from 9439 git processes and 25.6 s to 14 and
0.5 s, with the same 2358 files held.

## Proof

`tests/core/test_homedoor_calls.py` counts the git processes of a `begin`, a log collection and a
refresh, with 2 files and with 40. The counts must be equal. On the old code all three fail
(19 against 209, 17 against 321, 27 against 141).
