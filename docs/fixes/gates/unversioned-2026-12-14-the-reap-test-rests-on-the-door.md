# 2026-12-14: the reap test rests on the door's flag, not on its own setup

**What was wrong.** The note this one corrects —
`docs/fixes/gates/unversioned-2026-12-14-the-nda-guard-never-passes-what-it-did-not-read.md` — mended a real fault
and then proved it with a test that supplied the fix itself. `tests/test_reap.sh` set
`remote.origin.followRemoteHEAD never` on the test repository before asking the door to refuse, so the case
"with no origin/HEAD and no --base, the door refuses instead of guessing main" passed whether or not
`bin/forge/reap.sh` held `origin/HEAD` off: delete the door's flag and the test stayed green. A test that holds the
behaviour off itself proves nothing about the door.

The same change also added an entry to the model allow list in `tests/test_relaunch_one_seat.sh` that no case in
that file names, that fixed no failing case at the merge base or on main, and that the corrected note then described
as "the model it names".

**The mend.** The reap test sets no `followRemoteHEAD` of its own: the repository keeps the fetch tool's default,
`origin/HEAD` is deleted, the door is asked to sweep, and the case now asserts two things — that the door refused,
and that the door's own fetch left `origin/HEAD` unset. The case therefore rests on
`git -c remote.origin.followRemoteHEAD=never fetch` in `bin/forge/reap.sh`, and fails when that flag is gone. The
allow-list entry is dropped, and the test is back to the letter it carried at the merge base.

**Proof.** `git -c remote.origin.followRemoteHEAD=never` matters only where the fetch tool writes a missing
`origin/HEAD` back, which it has done since 2.48. The bite was therefore measured on two tools: this machine's
2.43.0 (which cannot reproduce it) and a 2.54.0 from the store (which can).

| command | result |
|---|---|
| `PATH=<git-2.54.0>/bin:$PATH bash tests/test_reap.sh` | all passed |
| the same, with the door's flag reverted to a plain `g fetch` | **3 failed** — "with no origin/HEAD and no --base, the door refuses instead of guessing main", "…and the door's own fetch did not write origin/HEAD back", "…and the refusal names the door that sets it" |
| that revert, back on this machine's 2.43.0 | all passed (71 ok) — 2.43 has no `followRemoteHEAD`, so the case cannot bite there |
| `bash tests/test_reap.sh` (flag restored, 2.43.0) | all passed (71 ok) |
| `bash tests/test_relaunch_one_seat.sh` | 6 ok, 0 failed |
| `bash bin/gates/tests/test_nda_guard.sh` | 39 passed, 0 failed |

The revert was measured and restored; the tree carries the door's flag.

**Source.** Pull request 1158, the judge's items 1 and 2, at head `b0be2c009e3a3f2c38f1b5f176e7dea91ebcd959`.
