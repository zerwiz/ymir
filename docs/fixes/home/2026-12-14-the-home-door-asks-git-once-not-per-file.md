## home · unversioned · 2026-12-14 — the home door asks git once, not once per file

### Why

One claim release took 4 min 10 s and `claim.sh show` timed out at 60 s (P-0107). Every claim begins with the home
door's refresh, which started three or four git processes for each file the seat held. On a seat holding 8,104 files
that was 29,768 processes and 101 s per refresh.

### What changed

The batched `ymir/homedoor/` (blobs, file hashes and attributes in one git call for all files; the taken files checked
out in one call) reached main first through #1192, which mended the same fault. This branch's own copy of that change
was dropped when it caught up with main, and main's code is kept. What lands here is the test, which guards #1192's
code: a refresh over 300 held files stays under a fixed number of git calls.

### Test

`tests/core/test_homedoor.py`: a refresh over 300 held files makes under 40 git calls (the per-file code made 2,730, so
the test fails on it). With main's #1192 code: 29 passed.

### Files

`tests/core/test_homedoor.py`

## CHANGE LOG

- **2026-12-14** — the heart's PR loop, catching #1194 up with main: #1192 landed the same batching first, so this
  branch's `ymir/homedoor/` change is dropped for main's and only the test lands. What changed, Test and Files say so.
