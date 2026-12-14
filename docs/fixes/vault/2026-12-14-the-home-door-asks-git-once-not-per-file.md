## vault · unversioned · 2026-12-14 — the home door asks git once, not once per file

### Why

One claim release took 4 min 10 s and `claim.sh show` timed out at 60 s (P-0107). Every claim begins with the home
door's refresh, which started three or four git processes for each file the seat held. On a seat holding 8,104 files
that was 29,768 processes and 101 s per refresh.

### What changed

`ymir/homedoor/`: blobs, file hashes and attributes are read in one git call for all files; the files a refresh takes
are checked out in one call; the log collector tests the name before asking git. What is held, updated or sent is the
same as before. On the same seat the refresh now takes 1.2 s and `claim.sh show` 0.9 s.

### Test

`tests/core/test_homedoor.py`: a refresh over 300 held files makes under 40 git calls (the old code made 2,730).
`tests/test_claims_ledger.sh`: one release among 300 claims takes under 5 s.

### Files

`ymir/homedoor/client.py`, `ymir/homedoor/common.py`, `tests/core/test_homedoor.py`, `tests/test_claims_ledger.sh`
