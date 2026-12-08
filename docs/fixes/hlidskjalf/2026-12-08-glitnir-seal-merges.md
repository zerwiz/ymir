# hlidskjalf · 2026-12-08 — Seal merges, and Request changes reaches the PR

**Component:** hlidskjalf · **Branch:** `yggdrasil/glitnir-every-project` · **Plan:** 401 (the home's ledger)
**Files:** `bin/agents/pr-seal.sh`, `bin/agents/tests/test_pr_seal_operator.sh` (new),
`bin/gates/checks.d/9250-pr-seal-operator.sh` (new), `apps/hlidskjalf/server/index.ts`,
`src/components/PRCard.tsx`, `src/services/api.ts`, `src/types.ts`, `docs/features/hlidskjalf-the-control-plane.md`

## Why

The operator pressed **Seal** and asked whether anyone then merges. No one did. Seal changed the card on the
screen, wrote a `pr.sealed` line in the stream, and showed a toast saying *"Observed into the well; rune carved"*.
None of that was true: nothing reached the gate, GitHub, the Runes ledger or the well, and a reload erased it.
**Request changes** was the same: a local state change only. On this machine every review and merge watcher is
switched off, so a Ymir PR waited for a hand that was not coming. His word: *"somebody needs to merge also"*.

## What changed

**The operator's road in `pr-seal.sh`.** `pr-seal.sh operator <n> --repo <owner/repo> --head <sha>` is a fourth
road beside watch, the judge's road and the author's road. His click is the approval. Every check of the judge's
road still runs at the instant of the merge:

- the repository is in the registry, and `gh` acts as his own login;
- the head is the one he saw;
- every check is green and none is pending;
- the PR is mergeable, not a draft, has no `hold` label, and the `.seal-hold` brake is off.

The merge uses `--match-head-commit`, the house's merge method and a written body. It is never forced. It carves
one Runes entry and queues a wake so the arm knows main moved. The road is set by the verb, never by the caller's
environment.

**Two doors on the gate.** `POST /api/reviews/seal` calls that road and returns the merge commit, or the refused
condition with its reason. A "not now" refusal (pending, held) says it can be tried again. `POST
/api/reviews/comment` posts his *Request changes* note as a comment on the PR, after checking the repository is in
the registry. Both doors answer only his own window: loopback peer and host, same origin, a JSON body. A page from
another site, a form post, or a request through a proxy header is refused. After a merge, that repository's cache
is dropped so the card leaves the board on the next read.

**The card.**

- **Seal — merge** opens a confirmation that says what will happen. It shows *Merging…* while the door runs, then
  either *Merged* with the commit or a toast naming the refusal.
- A card whose CI is failing shows *CI failing* and cannot be sealed. An APPROVED card is no longer frozen,
  because approved is exactly what can be merged.
- The lint card says it is Ymir's own gate and not a pull request, and carries no buttons.
- Each card carries its head commit (`headRefOid`), so a seal merges that head or nothing.

**A faster board.** The PR cards no longer wait on the lint gate: if it has not answered by the time the
repositories have, a placeholder stands in and the next poll has the result. Eight repositories are read at once
instead of four, and the client waits up to 90 s for the board instead of abandoning it at 10 s. A cold board of
the watched projects now paints in about 5 s instead of 38 s.

## How it was proved

- `bash bin/agents/tests/test_pr_seal_operator.sh`: 16 pass. His click merges once, pinned to the head, with
  the body, a Runes entry, the wake and the `sealed` row. None of these merge: a foreign repo, red, pending, draft,
  hold label, a moved head, `.seal-hold`, a wrong identity, or the environment trying to change the road.
  Registered as the gate `pr-seal-operator` (`checks.d/9250`).
- No regressions: `test_pr_seal_own.sh` 32 pass, `test_judge_merge.sh` 78 pass.
- `tsc --noEmit`, `vite build` and the server bundle are all clean.
- Against a scratch gate and the real repositories, without merging anything:
  - a cross-site request, a request with no origin, a form post and a bad head were each refused;
  - a seal with a deliberately wrong head ran the whole road in 3 s and refused with *head moved*;
  - a foreign repo was refused as *not the house's*;
  - the comment door refused an empty note and a foreign repo.
  The real PR afterwards: still open, no comments.
- The built page in headless Chromium: Seal enabled on green cards and disabled on a failing one, the lint card
  without buttons, the confirmation's text correct, Escape closes it. No page errors.
