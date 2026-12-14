## forge · unversioned · 2026-12-15 — one unjudgeable repository no longer burns every judge slot

The review clock planned eight judges on the heart's pass and seated none: 112 heads waited. The first repository in
its list had open PRs but no clone on any seat, so each seat refused it ("no local clone"). `place()` in
`bin/forge/review-watch.sh` dropped the plan's slot together with the seat, so all eight slots went on that one PR and
every repository after it got nothing. The same pass would also have spent a judge on a PR labelled `hold`, which
`pr-seal.sh` never merges.

### What changed

- A seat that refuses a repository is marked bad for that repository only. Its slot stays in the plan and is used for
  the next repository's PR.
- The keeper lists PR labels and skips a `hold` PR, as it already skipped a draft.

Test: `bin/forge/tests/test_judge_place.sh`, the case "a repository no seat can judge does not burn the slots of the
next one" (33/0; red on the old `review-watch.sh`, 32/1).
