## forge · unversioned · 2026-12-15 — the verdict record is one validated file, and holds and stuck steps expire

Plan 439: the judge-to-merge chain kept verdicts, claims, holds and heads in prose and per-seat markers, so a
judge's report rewording could flip an approval, a stale hold refused merges for days, and a stuck step had to be
moved aside by hand.

### What changed

- `bin/forge/judge_place.py` now owns the one verdict record at
  `state/verdicts/<owner>-<repo>-<pr>/<head>.json` (`record` / `show`). It validates the schema and refuses a
  newline, control byte, mismatched head or non-40-character head on write, so a remote or hostile report cannot
  retarget a verdict (P-0128). One record per head: a reworded report or a second judge's opposite verdict never
  flips it; a newly seated judge (newer judged record) or a report reworded after a void (`--reingest`) is the only
  road to a new verdict (P-0098, P-0172).
- `bin/forge/judge-merge.sh` reads the verdict from that record instead of the report's prose, moves a voided settle
  aside and re-reads a report reworded after its void (P-0172), claims the merge through the breaker's
  one-side-effect key, and gives its PR comments the same breaker key (P-0067).
- `bin/forge/rework-spawn.sh` asks the record for the verdict and its items, keeping `YMIR_REWORK_ITEMS` for the
  cross-repository hand-off (P-0044, P-0108); the harness still comes from `agents.yaml` (P-0119).
- `bin/forge/seal-hold-lib.sh` is the one reader of `state/.seal-hold`: it carries a reason, an owner and an expiry,
  and an expired hold no longer stops a merge. `bin/agents/pr-seal.sh hold`, `bin/forge/ship.sh`,
  `bin/forge/ship-watch.sh` and `bin/time/saga-session-start.sh` (the head) use it (P-0041).
- `bin/forge/pr-replay.sh` releases the judge claim, moves a void aside and re-seats the judge once; the keeper in
  `bin/forge/review-watch.sh` runs it for a void older than `YMIR_REPLAY_AFTER`.
- `bin/agents/claim.sh` writes `owner`, `ttl` and `expires` with every claim and reads the claim's own TTL.
- `bin/forge/pr-seal.sh watch` reads the merge tier before it raises a "seat seals it now" wake (P-0141).

Test: `bin/forge/tests/test_verdict_record.sh` (gate `verdict-record`): newline injection, one head/one record, a
reworded report after a void, stale and active holds, the breaker merge key, `pr-replay`, and the merge-tier notice.
