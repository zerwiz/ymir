## records · unversioned · 2026-12-14 — the rescue never pushes a confidential project, and a public remote learns no machine name

### Why
The judge of #1157 (a gather batch that held an older copy of this branch) found three faults that are also on
#1148's head:
1. `clean --apply` rescued a confidential (`secrecy:` / NDA) project. It committed the copy, pushed it and opened a
   pull request (RULES/15).
2. The rescue put the machine's name in the branch, the commit, the PR title and the PR body. It also pushed every
   untracked file that passed only the secret-shape filter to any remote, public ones included (RULES/04).
3. The session head grew past its budget with the ledger's head-core line and the digest inside the landing block.

### What
1. `cmd_clean` keeps a confidential copy and says why. Its work is never committed or pushed.
2. `Registry.known_private()` reads the measured `handling.visibility`. Only `private` or `internal` counts as
   private. For any other remote:
   - the branch is `cleanup/<date>`;
   - the commit, title and body say "a fleet machine";
   - `rescue_files(untracked=False)` holds untracked files back on disk, so only changes to tracked files are carried.
   A private remote keeps today's behaviour.
3. The digest is its own section (`saga-session-start.sh --section copies`). The head-core line is folded from 445
   to 200 bytes.

`docs/features/the-project-ledger.md` says all of this.

### Files
- `bin/records/project_copies.py`, `tests/test_project_ledger.sh`
- `bin/time/saga-session-start.sh`, `bin/time/saga-head-core.md`
- `docs/features/the-project-ledger.md`
- `docs/fixes/records/unversioned-2026-12-14-the-rescue-keeps-confidential-and-public-safe.md`

### Verified
- `bash tests/test_project_ledger.sh`: 93 passed, 0 failed. On the previous `project_copies.py`: 87 passed, 6 failed
  (confidential rescued, untracked planned, the machine in the branch and the commit, the untracked file pushed).
- `bash bin/time/tests/test_saga_head.sh`: 39 passed, 3 failed, the same three as main on this machine. Main's head
  here measures 8219 bytes against a budget of 8192, because the measure depends on the live home. CI's `saga-head`
  row passes.

## CHANGE LOG

- **2026-12-14** — opened (the heart's PR loop).
