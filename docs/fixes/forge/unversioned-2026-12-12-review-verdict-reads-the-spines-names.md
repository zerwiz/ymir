## forge · unversioned · 2026-12-12 — review-verdict.sh reads the names the review spine writes

### Why

The judge's verdicts are written under two names. The review spine (`bin/agents/eindri-review-spawn.sh`) writes
`pr-<owner>--<repo>-<n>-review.md`; this door's own `write` and the review seat write `pr-<n>-review.md`. `show` and
`list` read only the second, so `review-verdict.sh show 999` refused a verdict that was on disk as
`pr-zerwiz--ymir-999-review.md`, and `list` left every spine verdict out. Found while building Landviði's Reviews app
(plan 406 §3.8); the design steward named it as this door's to fix.

### What changed

- `show <n> [--repo owner/repo]`: with `--repo`, the spine's name first (lower-cased, as the spine writes it), then the
  bare number. Without it, the bare number, then the one spine file for that number; when several repositories have a
  verdict for the same number, it refuses (exit 3) and names them, so a verdict is never shown for the wrong repository.
  `--json` is still accepted.
- `list`: both names, with a `repo` column (`verdicts[4]{pr,repo,head,verdict}`; empty for a bare-number file).
- Test: `bin/forge/tests/test_review_verdict_names.sh` (8). Against main's door it fails 5 of them.
