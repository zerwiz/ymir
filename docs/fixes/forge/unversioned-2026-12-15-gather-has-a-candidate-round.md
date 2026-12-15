## forge · unversioned · 2026-12-15 — gather pushes a candidate, and its merge clears the marker

- `bin/forge/gather.sh --candidate [--plan N]` gathers, gates and pushes with no pull request, marks this machine and
  prints the line each other machine runs.
- `bin/agents/pr-seal.sh` calls `runtime-candidate.sh landed` after a merge. When the merged branch is the candidate,
  the marker and the interim `environment.d` line are removed and every arm holder is sent the command.

Test: `.agents/tests/gather.test.sh`, `bin/engine/tests/test_runtime_candidate.sh`.
