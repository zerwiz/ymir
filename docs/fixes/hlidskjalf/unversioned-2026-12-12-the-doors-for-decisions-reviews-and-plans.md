## hlidskjalf · unversioned · 2026-12-12 — the doors Landviði's Decisions, Reviews and Plans apps read

### Why

Plan 406 §3.8 and §10.5 ask for three more Landviði apps: Decisions and wakes, Reviews, and Plans. Each reads the gate,
never a collector of its own. Three facts the apps need were not in the gate's answers:

- `/api/pending` flattened a decision into one string (`D-0001 question → recommended: …`), so a window had to parse
  the id back out of prose to answer it, and a wake carried no line to point at.
- `/api/reviews` had no verdict. Forseti's judgement of a PR lived only in `<state>/eindri-reports/`.
- `/api/plans` read one ledger (Ymir's own). The house already has one door to every shelf the registry names,
  `bin/records/plans-state.sh` (plan 298), and no surface used it.

### What changed

- **`bin/seat/pending.sh`**: an item may carry detail fields. A decision carries `id`, `question`, `recommend`, `why`
  and `decision_kind`; a wake carries `line` and `text`. The four old fields are unchanged, so every older reader
  still reads. Test: `bin/seat/tests/test_pending_detail.sh` (on a fixture home, with `gh` stubbed).
- **`apps/hlidskjalf/server/verdicts.ts`** (new): reads the judge's file for one PR. The spine's name
  (`pr-<owner>--<repo>-<n>-review.md`) is read first; the older seat's bare number (`pr-<n>-review.md`) is trusted
  only when its text names that repository, or names none and the repository is Ymir's own. The verdict is read the
  three ways judges have written it (the `verdict[1]{result,…}` row, a `verdict:` line, a first line that is the
  result). A file with none says `unread`; a review that ended without one says `none`; a moved head is `stale`.
  Test: `apps/hlidskjalf/server/verdicts.test.ts` (10).
- **`/api/reviews`**: each card the judge has seen carries `verdict`.
- **`/api/plans?scope=all`**: runs `plans-state.sh --json` (cached a minute) and answers every plan with its state, the
  evidence for it, realm and project, and `library`, the path Bilskirnir's Library opens. `/api/plans` without the
  parameter is unchanged.
- **Docs**: `docs/features/the-fleet-views.md` gains the three shapes. The woven indexes (`bin/*/INDEX.md`) are
  rewritten from the tree for the new test and callers.

### Proof

Run from this branch on a side port (`PORT=3989 bun run server/index.ts`), on a dev seat: `/api/plans?scope=all`
answered 490 plans over the registry's 3 present shelves, with `library` set for Ymir's own plans and empty for a
project kept in its repository; `/api/reviews` answered 25 cards, one with a verdict (`zerwiz/odrerir#6`, `APPROVE`,
not stale), the only PR this seat's judge has seen. The default `/api/plans` still answered its one ledger.

### Found on the way

- The registry names 4 plan shelves (one absent). The home holds 31 plan folders under `svartalfaheim/`, so most
  ledgers are not in `plans-state.sh`'s answer until their project rows name them (`records.in_home.plans`).
- `bin/forge/review-verdict.sh show <pr>` reads only `pr-<n>-review.md`, while the review spine writes
  `pr-<owner>--<repo>-<n>-review.md`, so `show 999` refuses a verdict that exists.
