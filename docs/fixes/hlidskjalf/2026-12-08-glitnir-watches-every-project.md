# hlidskjalf · 2026-12-08 — Glitnir watches every project, not one repository

**Component:** hlidskjalf · **Branch:** `yggdrasil/glitnir-every-project` · **Plan:** 401 (the home's ledger)
**Files:** `apps/hlidskjalf/server/index.ts`, `src/gates/Reviews.tsx`, `src/components/PRCard.tsx`,
`src/app/Rail.tsx`, `src/state/store.ts`, `src/services/api.ts`, `src/types.ts`, `bin/forge/warden-policy.py`,
`bin/forge/tests/test_review_projects.sh` (new), `bin/gates/checks.d/9240-review-projects.sh` (new),
`docs/features/hlidskjalf-the-control-plane.md`

## Why

The operator asked why he could not put whatever project he is working on into the Reviews gate and watch
every project's pull requests in one list. The board could only ever show one repository: `reviews()` read
`git -C ROOT remote get-url origin` and fell back to a literal default. So the gate showed its lint card, the
tiles read `0`, and the rail badge read `1` (the lint card, which is not a pull request) while the review
keeper (`bin/forge/review-watch.sh --keeper`) was already watching every repository the registry names.

Two smaller faults came with it. A cold read (the repository plus the lint gate) outlived Bun's 10 s idle cut,
so the first request's reply was dropped and the board painted blank until a later poll found the memo warm.
And `runAsync` swallows a failure into an empty string, so the "a gh failure is reported" promise of the
2026-09-24 audit could not actually fire.

## What changed

**The list is the registry's.** `warden-policy.py projects [--json]` is a new verb on the door the keeper
already uses: every registry row with a `git:` block, once, with its project id, name, and whether the board
watches it. A row is watched when the operator's hand is on it (the keeper's own `kept` rule); `watch: true`
puts an organisation's repository on the board and `watch: false` takes one of his own off. An upstream the
house only tracks is listed but not watched. No repository is written in the server or the page.

**Each repository answers for itself.** `/api/reviews` reads the watched rows (default) or every row
(`?scope=all`), at most four at a time, 20 s each, and returns one row per repository: `ok`, the count, or the
error that `gh` gave. A failed read is a named row and a chip marked *unread*, and it is left out of the
counts, so a `0` is a measurement. Each repository is cached by itself: a minute when it has open PRs, five
when it has none, thirty seconds after a failure. The lint card is cached on its own and read side by side
with the repositories, and the route asks Bun for a 120 s timeout so a cold read is answered, not dropped.

**The board.** A *Watched · Every project* switch (kept across reloads), a chip per project with open PRs plus
*All projects*, a project tag on every card, the tiles counted over the selection, a line saying how many
repositories were read and how fresh the newest read is, and a hint naming where a missing project is added.
Cards are newest first. *View diff on GitHub* opens the PR's changes page when GitHub gave its URL. The rail
badge counts real pull requests only.

**Not moved:** sealing is still the operator's click, Mjollnir still never force-merges, and no watcher is
started from the board.

## How it was proved

- `bash bin/forge/tests/test_review_projects.sh`: 10 pass (own watched, upstream not, `watch:` both ways,
  duplicates folded, a row without `git:` skipped, no registry is exit 1 and no list). Registered as the gate
  `review-projects` (`bin/gates/checks.d/9240-review-projects.sh`), which passes through `ci-verify.sh`.
- `bash bin/gates/tests/test_warden_lib.sh`: 28 pass, unchanged.
- `npx tsc --noEmit` clean; `vite build` clean; the server bundles.
- A scratch gate on a spare port against the real registry: the watched scope read every watched repository
  and found open PRs in several where the old board said 0. *Every project* read all but one and named that
  one (`HTTP 502` from GitHub) instead of counting it as zero. A warm answer took under a millisecond.
- The built page against that gate in headless Chromium at 1440 and 390 px: switch, chip filter, tiles,
  reload keeps the scope, no page errors.
