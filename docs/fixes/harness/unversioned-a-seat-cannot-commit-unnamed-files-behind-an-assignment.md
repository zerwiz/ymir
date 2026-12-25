## harness · unversioned · 2026-12-25 — a seat cannot commit unnamed files behind an assignment

### Why
Plan 459's council asked for a fixture test before any widening of the Claude seat profiles: `BROKK_STATE_OVERRIDE=… git commit` with unnamed files must be refused. It was not. The profiles' prefix rules `Bash(git add -A:*)` and `Bash(git commit -a:*)` do not match once an assignment stands in front of the command, and the profile allows `Bash` as a whole.

The push guard is the PreToolUse hook every Claude seat carries. It now reads `git add` and `git commit` by their own arguments. It refuses `-A`, `--all`, `.`, `:/` and `commit -a`/`--all`, whatever assignment, wrapper or `bash -c` carries them. A commit of named paths still runs, and so do `-p`, `--amend` and a message that contains `-a`. The same test file holds the council's second ward: no directory that a profile or a rendered seat adds reaches a sibling seat's worktree or state dir.

### Files
- `src/ymir_runtime/push_guard.py`
- `src/ymir_runtime/tests/test_seat_widening_wards.py`
