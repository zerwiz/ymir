## forge · unversioned · 2026-12-13 — a control that names the head, and a scanner that cannot run

### Why
Two more ways the shaped control scan in `bin/forge/judge-merge.sh` could spare a head failure:

- **a control that names the head.** The shaped heading and the `control:` line were spared on shape
  alone, so `## On main vs the head` and `control: at the judged head 2 failed` hid a head result. A
  control argues about the base; the moment it names the head it is a head claim, and it is scanned.
- **a scanner that cannot run.** The filter is a python program. If it failed or exited non-zero the
  scan string was empty, nothing matched, and the approval stood — the whole door failing open on one
  missing interpreter.

The head check now searches anywhere in the heading or line rather than at its first character, and a
non-zero exit from the scanner falls back to scanning the raw report, so a broken filter refuses an
approval instead of passing it.

### Files
- `bin/forge/judge-merge.sh`
- `bin/forge/tests/test_judge_merge.sh`

### Proof

- `bin/forge/tests/test_judge_merge.sh` (group `6c-bis`) gains two cases, one per escape, each
  asserting the void fires and nothing merges: a control heading naming the head, and a `control:` line
  naming the head.
- `bash bin/forge/tests/test_judge_merge.sh` → **115 passed, 0 failed**.
- `bash bin/gates/guards.sh --base origin/main` → every changed-path ward PASS.

## CHANGE LOG

- **2026-12-13** — written with the change, after the judge of PR #1143 found the head-exclusion guard
  anchored at column 0 and the `control:` branch skipping the head check entirely.
