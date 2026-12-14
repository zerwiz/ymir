# 2026-12-14: the NDA guard never passes what it did not read

**What was wrong.** `bin/gates/guards/nda-guard.py` read a failed `git` as an empty, clean diff, and skipped a
named file it could not open. Both ended green with nothing judged. `bin/forge/reap.sh` fetched with git's default
`followRemoteHEAD`, which on git 2.48 and newer writes a missing `origin/HEAD` back, so the refusal to guess a
default branch never fired.

**The mend.** A git failure prints "NOTHING was judged" and exits 1. A file named on the command line that cannot
be read is a refusal. The reaper fetches with `followRemoteHEAD=never`. `tests/test_relaunch_one_seat.sh` allows
the model it names.

**Proof.** `bash bin/gates/tests/test_nda_guard.sh`, `bash tests/test_reap.sh`,
`bash tests/test_relaunch_one_seat.sh`.

**Source.** Saved work of the errand `sindri-checks-that-lie-the-ward`. Its other parts reached main through
pull request 1052 and were dropped here.
