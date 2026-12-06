# 08 — Delivery Gate & Worktree Engine

## 08.1 Every Change Leaves by Pull Request

**No direct pushes to `main` or any protected branch**, except by the two roads below. Every other change (code,
config, docs, scripts) must:

1. Be done in a Yggdrasil worktree on a feature branch
2. Pass all local gates (lint, typecheck, tests)
3. Be pushed as a branch
4. Be opened as a Pull Request via `gh pr create`
5. Be reviewed by the judge (08.4, *Who reviews*)
6. Be merged through the PR interface by a merger named in 08.4, **never locally**

A local merge on a verbal "word" is a decision, not a delivery. The gate is only fed by a PR. If work is already on
local `main`, ship it as a PR (a branch at that commit) before doing anything else.

### Road one: a push of documents only may land on `main`

A one-line document fix does not need a branch, a PR and a merge. A push may land directly on `main` when **every file it changes** is a document by this exact
set, and the push is a fast-forward of what `main` already is.

| Path | What may change | Why the limit |
|---|---|---|
| `docs/**/*.md` | added or modified | the person-facing pages |
| `docs/fixes/<component>/*.md` | **added only** | a fix note is never rewritten (Rule 06) |
| `RULES/*.md` | added, or modified with **zero deleted lines** | a rule edited in place changes the law, so it is reviewed by PR (Rule 06) |

Everything else still leaves by PR. That includes:

- code, scripts, config and apps, anywhere;
- `AGENTS.md`, `CLAUDE.md` and any skill, because they change how agents behave;
- `docs/features/_catalogue/**`, because those fragments are woven into `FEATURES.md`;
- any non-Markdown file under `docs/`;
- a deletion or a rename, even of a document (Rule 11);
- a push that is not a fast-forward, or that creates or deletes `main`.

A push that mixes one document with one line of code is a code push. It goes by PR.

> [!IMPORTANT]
> A rule change is a document, so it may land on `main`. But **a rule change still carries its
> fix note** in the same push. A change of law keeps its record. Other document-only pushes owe
> no fix note.

**How it is enforced.** `bin/gates/guards/branch-guard.sh` judges each pushed ref. A push to a
protected branch passes only when `branch-guard.sh --documents <remote-sha> <local-sha>` says
the range is documents only; otherwise it is refused and the refusal names the first file that
is not a document. `bin/gates/guards/fixes-guard.sh` asks the same question, and owes no note for
a document-only range unless a `RULES/` file changed. Every other pre-push ward still runs, and
CI still judges `main` after the push. The tests are
`.agents/tests/branch-guard-documents.test.sh`.

### Road two: errands sent out together ship as one batch

When several errands are dispatched together, one push for all of them beats one push per errand: everybody goes
through the gates once, and nobody races `main`.

1. Each errand's brief says `Delivery contract: mode=batch` (`bin/agents/erindi-brief.sh <id> <repo> --mode batch`).
2. Each errand commits on its own `eindri/<id>` branch, runs its own tests, leaves `git status` clean, records its work
   in the well, and acclaims `committed on eindri/<id> (not pushed)`. **It never pushes and never opens a PR.**
3. The helm gathers the batch with **one door**: `bin/forge/gather.sh <id…>` or `bin/forge/gather.sh --finished`. It
   makes one integration worktree from fresh `origin/main`, merges each branch there, and stops on a conflict, naming
   the branch and the files. The helm resolves the conflict in that worktree and runs `gather.sh --continue <batch>`.
4. The door runs the pre-push gates **once** on the gathered head, pushes **one** branch and opens **one** PR. The PR
   body lists every errand with its one-line acclaim.
5. The door records the batch in the well and appends `done: shipped in PR <url>` to each errand's status, so no
   errand is gathered twice.

The gathered PR is reviewed and merged like any other (08.4). **A lone errand may still push its own PR**
(`--mode direct-PR` or `no-mistakes`); the batch road is for errands that run at the same time. The how-to is
`docs/features/gather-a-batch.md`. The tests are `.agents/tests/gather.test.sh` and
`.agents/tests/erindi-brief-batch.test.sh`.

### Merged is not done

A merged change is **delivered**, not **done**.

| Stage | What it means |
|---|---|
| **merged** | the gates passed and the PR is on `main` |
| **released** | the change is in a release that a seat's pin points at (`bin/engine/release.sh flip`) |
| **done** | it has run **live, on the machine whose role it serves, for a day**, with the proof recorded: the command that shows it working, its output and the date, appended to the change's fix note or feature page |

A worker's report, a PR body, a plan or a wake never says *done* for a change that has only merged or released; it says
which stage it reached. A test with stand-ins proves the code, not the house; only the live run proves the house.

## 08.2 Yggdrasil Worktrees Use treehouse

**All worktree operations go through `treehouse`** (github.com/kunchenguid/treehouse).
Never use raw `git worktree` commands directly.

| Operation | Command |
|-----------|---------|
| Create worktree | `bin/forge/yggdrasil.sh create <branch>` |
| List worktrees | `bin/forge/yggdrasil.sh list` |
| Remove worktree | `bin/forge/yggdrasil.sh remove <branch>` |
| Sync worktree | `bin/forge/yggdrasil.sh sync <branch>` |

The `bin/forge/yggdrasil.sh` script is the Norse shell over the treehouse engine.
It handles:
- Branch creation from correct base
- Worktree path management under `.yggdrasil/<agent-id>/`
- Remote tracking setup
- Cleanup on completion

## 08.3 Utgard Sandboxes Use sandcastle

**All untrusted code, dynamic skills, and sub-agent tasks run inside Utgard**
via `sandcastle` (github.com/mattpocock/sandcastle, @ai-hero/sandcastle).
Never run untrusted code on the host.

| Operation | Command |
|-----------|---------|
| Spawn sandbox | `bin/forge/utgard.sh spawn <profile>` |
| Run in sandbox | `bin/forge/utgard.sh run <profile> <cmd>` |
| Destroy sandbox | `bin/forge/utgard.sh destroy <id>` |

Utgard enforces: CPU/RAM/timeout caps, no host root, no network by default.
A failed Utgard execution never touches main.

## 08.4 Enforcement

- **Pre-push hook** (installed by `bin/engine/ymir-install.sh`) rejects direct pushes
  to protected branches
- **CI gate** (`.no-mistakes.yaml` + `no-mistakes` skill) validates PRs before
  merge
- **Mjollnir pipeline** (`bin/forge/mjollnir.sh`) automates issue → worktree → PR

### Who reviews

**Every PR in the house's repositories is reviewed by the judge** (except one merged by the author's road, below), and
the judge is Claude Opus (the figure `forseti` in the home's `config/agents.yaml`: harness `claude`, model `opus`).
The verdict is the seal.

| Step | The rule |
|---|---|
| **Who reviews** | the judge, spawned for every PR the moment it opens or changes head (`bin/agents/eindri-review-spawn.sh --pr <url>`, once per head): by the seat that opened it, or by the heart's keeper for a PR no seat has claimed (a collaborator's included) |
| **How it judges** | in a **fresh context**, running the gates itself: a claim read from a packet is not evidence; the tests run where the merge will land |
| **What it judges** | the brief the PR answers, the diff, the house's rules floor, the gates' state, and the PR's identity and private-data wards |
| **APPROVE** | the PR merges **at once**, once *When a pull request merges* below holds at that instant |
| **NEEDS-REWORK** | no merge; the verdict's items go back to the PR's author (the errand's seat, or the collaborator) as one line each |
| **A red or pending gate** | no merge, even on approval; the judge names the failing row and waits for the next head |

`bin/forge/review-watch.sh` is the trigger: it asks for a judgement and never merges.

### When a pull request merges

A PR merges when the judge approved its current head and every condition holds, **re-read at the instant of the
merge**: a green from an hour ago is not evidence.

| Condition | The rule |
|---|---|
| **The gates** | every required check concluded SUCCESS (today `whole-tree`), no check is pending, and GitHub reports the PR `MERGEABLE` with no DIRTY, BEHIND or BLOCKED state |
| **The head** | the head is the head the judge approved; a head that moved after the judgement is judged again |
| **The brake** | `state/.seal-hold` on the merging machine stops every merge and says why; a PR labelled `hold` or marked draft is never merged |
| **Whose name** | the merge is made under the operator's own account; a merger that would merge under any other person's git identity refuses and says so. The merging identity can merge and cannot force-push, delete a branch or administer |
| **The method** | a gathered batch (head `yggdrasil/gather-*` or `gather/*`, or a body saying it was gathered by `gather.sh`) takes a merge commit, so each errand's history stays; every other PR a squash. `bin/forge/merge-method.sh` is the one place the choice is made, and `ship.sh` and `pr-seal.sh` ask it. A squash carries a written body, so no co-author trailer publishes a private mailbox |
| **The record** | one Runes entry per merge (`bin/records/runes-append.sh`), carved by the merge, naming the PR, its head sha, its merge commit, the reviewer and the moment; a merge whose record cannot be written is refused |
| **Still never** | no merge on red, pending or conflicted, under any flag; no force-push; no local merge into `main` |

A refusal names the condition that failed and stops; it never retries blindly. On a red PR the merger names the failing
row, and the operator decides: fix it, or merge anyway from his hall with an explicit second click.

### Who merges

- **The heart's keeper** (the merge door on the always-up machine) merges every approved PR in the house's
  repositories, whoever's agent opened it. The fleet's own overlay, kept in the home, may say more about who merges.
- **A seat seals its own PR** the moment it is green, because a PR left open is a branch drifting from a moving `main`.
  Its own means opened by this seat or an Eindri it dispatched: the PR body carries `Arm: <seat host>`, or its head is
  `eindri/<id>` for an errand this seat dispatched (`state/<id>.meta`). The seat's own agent runs
  `bin/agents/pr-seal.sh seal <n> --head <sha>`; the arm only wakes it.
- **The word arrives through Gná.** `bin/agents/pr-seal.sh watch` raises one WAKE line in `state/.wake-queue` per (PR,
  head sha), naming the PR, the head, the checks and the exact merge command. A PR that was green and is then superseded
  raises a new wake at the new head; a wake already carried is never raised again for the same head.
- **The operator** may merge anything from his hall with an explicit second click, revert, re-open a review, or
  withdraw a project's delivery switch.
- **A project's delivery switch.** `hodd/identity/projects.yaml` carries a `delivery:` key per project.
  `reviewer-merges` means the project's reviewer merges on approval as above, and the operator is told of every merge
  (MERGED with the record, or ASK with the question). `operator-merges`, the default for a project that names no key,
  means a PR is delivered when the operator merges it by his own hand. Changing the row is the whole switch, and it
  takes effect at the next judgement.
- **Never a worker merging its own branch** (except by the author's road, below), **never a timer alone**, and never a
  reviewer merging its own authored work. `bin/forge/queue-warden.sh` is hygiene only: it caps open PRs, flags stale
  ones and re-cuts a conflicting branch onto `main` under a new name; it never merges and never forces.

### Who mends a pull request

For every agent, on every seat:

1. **Only the heart's judge mends.** Any other seat reviews and reports; it commits and pushes nothing to the pull request.
2. **Another person's branch is theirs.** No commit lands on it unless its author asked.
3. **A commit carries a GitHub no-reply address**, never a private mailbox.
4. **Write the `## CHANGE LOG` heading yourself** in every document you add, so nothing has to be mended.
5. Refused by `bin/forge/review-mend.sh`? That is the answer. Do not do the same thing by hand.

### The author's road: a worker merges its own clean pull request

This opens **one** road. Every other road stays shut.

- **Push.** A worker may push its own branch (`eindri/<errand>`) when its brief says so. A push to `main`, a force
  push, `--all`, `--mirror` and `--no-verify` stay refused by the profile and by `bin/gates/guards/branch-guard.sh`;
  nothing here touches them. A worker briefed `--mode batch` still commits and does not push: the helm gathers.
- **Merge.** A worker merges its **own** clean pull request through one door only:
  `bin/agents/pr-seal.sh own <n> --repo <owner/repo> --head <sha>`. The door refuses unless **all** hold, read again at
  the instant of the merge:
  - the registry grants it for that repository (`bin/forge/warden-policy.py author-merges`): the row's posture is
    `direct-PR`, or the row carries `author_merge: true`; `author_merge: false` refuses even a `direct-PR` row, and a
    repository the registry does not list is refused;
  - the errand's record says `mode=direct-PR`: a batch, local-only or no-mistakes errand never merges its own PR;
  - the head branch is `eindri/<errand>` and this machine holds that errand's record — another hand's PR is never
    merged by this road;
  - the head is the head the worker names, every check is green and none is pending, the pull request is mergeable, not
    a draft, carries no `hold` label, and `state/.seal-hold` is absent;
  - `gh` acts as one of the operator's own logins.
- **Own means the caller's.** The door is run from the worktree the errand's record names, on the pull request's head
  branch, and by that errand's seat where the seat knows its id. These are script checks, not a credential fence.
- **Only the errand that owns the branch.** A rework errand pushing to another errand's branch, and a ship errand on a
  `pr-<repo>-<n>` branch, are refused by this road; their pull requests go to the reviewer as before.
- **No review comes first.** The author's road merges with **no prior review** by the judge or anyone else; the review is
  after the merge.
- **The one exception.** *Who reviews*, *When a pull request merges* and *Who merges* above name this road as their
  exception. Where the grant is absent, they stand unchanged.
- **The arm reviews what merged.** The door carves one Runes entry and queues one wake line naming the pull request, its
  head and its merge commit, so the arm holder reads what landed.
- **Raw merges stay denied.** `gh pr merge` in all its spellings, the REST and GraphQL merge calls, `judge-merge.sh` and
  `pr-seal.sh seal` stay denied in the worker profile. The door is the only road, and it is not among the denials.
- **Reviewers.** The judge's road (role `forseti`, `claude-judge.settings.json`, `pr-seal.sh seal … --head`) is
  unchanged; the author's road is the judge's road with two checks added, never fewer.
- **Where a project says no.** A project whose row has neither a `direct-PR` posture nor `author_merge: true` keeps the
  old law: its workers push when briefed, and the reviewer merges. The grant is the operator's own registry edit, never part of a code change; the fleet's own merge rule, kept in the home
  overlay, still decides who else merges.

The tool is `bin/agents/pr-seal.sh own`; the test is `bin/agents/tests/test_pr_seal_own.sh`.

## 08.5 References

- `bin/forge/yggdrasil.sh` — treehouse wrapper
- `bin/forge/utgard.sh` — sandcastle wrapper
- `bin/forge/mjollnir.sh` — issue→PR pipeline
- `.no-mistakes.yaml` — clean-PR gate config
- `RULES/02-agents.md` — agents are canonical, harness dirs are symlinks
- `RULES/05-platforms.md` — core portable, per-OS layers updated together

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- 2026-11-28 — added "Who mends a pull request": the heart only, never another person's branch unasked.
- **2026-12-05** — the worker seat of errand f6eee35a: added the author's road as a subsection of 08.4. The seal section, its *who merges* row, the
  green-PR **Who merges** row and the judge section now name it as their one exception. Was: "A worker never merges its
  own PR", "never a worker, never a timer alone", "never a worker merging its own branch", "every PR in the house's
  repositories is reviewed by the judge". The older dated sections of this rule are not folded here: that is a separate
  errand. Source: ymir PR #1007; the Allfather, 2026-12-05: "reviewers and pr workers need to be able to do that".
- **2026-12-06** — the worker seat of errand f6eee35a: the road also needs the errand's mode to be direct-PR (review of ymir PR #1007).
- **2026-12-06** — the counsellor seat, at the Allfather's word (RULES/06 rewritten): the `RULES/*.md` row of the document road now says a rule edited in place goes by PR. Was: "the rules are append-only".
- **2026-12-06** — the heart's keeper (forseti), mending ymir PR #1007 for the operator. Folded every
  older-form section into the numbered body (RULES/06 §1, *Fold on the next touch*): "2026-11-05 (appended), the seat
  seals its OWN PR" and "2026-11-21, if it passes the gates, it merges" became 08.4 *When a pull request merges* and
  *Who merges*; "Appended 2026-11-06, the delivery switch" became the delivery-switch line of *Who merges* and the
  fresh-context row of *Who reviews*; "Appended 2026-11-12, two more roads" (with its merge-commit paragraph) became 08.1
  *Road one*, *Road two* and the method row; "2026-11-14, the queue-warden is not a merger" became the warden line of
  *Who merges*; "2026-11-21, every PR is reviewed by Claude Opus" became *Who reviews*; "Who mends a pull request
  (2026-11-27)" moved under 08.4 unchanged; "2026-11-28, done means it has run live" became 08.1 *Merged is not done*.
  The author's road is now named once, in its own subsection, instead of in parentheticals. Removed from the body as no
  longer true: 08.1 steps 5-6 "Reviewed in Glitnir (human review)" and "Approved by the Allfather", "Exception: None",
  and the footer "Append-only. A correction is a new entry citing the old one". Source: the judge's review of
  `925ee3df9`, item 1; the Allfather, 2026-12-06: "your work are TO MERGE AND FIX THE ISSUES".
