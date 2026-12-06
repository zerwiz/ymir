# 08 — Delivery Gate & Worktree Engine

## 08.1 Every Change Leaves by Pull Request

**No direct pushes to `main` or any protected branch.** Every change — code,
config, docs, scripts — must:

1. Be done in a Yggdrasil worktree on a feature branch
2. Pass all local gates (lint, typecheck, tests)
3. Be pushed as a branch
4. Opened as a Pull Request via `gh pr create`
5. Reviewed in Glitnir (human review)
6. Approved by the Allfather
7. Merged via the PR interface — **never locally**

A local merge on a verbal "word" is a decision, not a delivery. It leaves
Glitnir with nothing to review. The gate is only fed by a PR.

**Exception:** None. If work is already on local `main`, ship it as a PR (a
branch at that commit) before doing anything else.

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

## 08.5 References

- `bin/forge/yggdrasil.sh` — treehouse wrapper
- `bin/forge/utgard.sh` — sandcastle wrapper
- `bin/forge/mjollnir.sh` — issue→PR pipeline
- `.no-mistakes.yaml` — clean-PR gate config
- `RULES/02-agents.md` — agents are canonical, harness dirs are symlinks
- `RULES/05-platforms.md` — core portable, per-OS layers updated together

---

*Append-only. A correction is a new entry citing the old one.*
---

## 2026-11-05 (appended) — the seat seals its OWN PR, and the word arrives through Gná

The Allfather's word, plan 190 §1:

> *"The arm holder ALWAYS NEED TO GET A NOTIFICATION IN THRU THE ARM on when a PR are done. And merge
> that PR directly. Otherwise main will move and merge will have conflicts"*

§08.1 above remains the law for every other change, and it remains the law for another hand's PR without
exception. What changes is one narrow case: **the seat's own PR, sealed by the seat's own agent, the moment
it is green** — because a PR left open is a branch drifting from a moving `main`, and every hour of delay
buys a rebase. The seal is not "skip review": review happens at open time, by the seat, before the base
moves, and the Glitnir surface still shows every PR; it simply no longer queues them.

```
seal[6]{condition,rule,evidence}
  "whose PR","THE SEAT'S OWN — opened by this seat or an Eindri it dispatched. Another hand's PR is NEVER merged by us","the PR body carries `Arm: <seat host>`, or its head is `eindri/<id>` for an errand this seat dispatched (state/<id>.meta)"
  "what state","CI green and no conflicts","every check concluded SUCCESS/NEUTRAL/SKIPPED, and mergeable MERGEABLE with no DIRTY/BEHIND/BLOCKED state"
  "who merges","the seat's own agent — the primary its roster names — never a worker (except by the author's road, 2026-12-05 below), never a timer alone","bin/agents/pr-seal.sh seal <n> is run by the seat; the arm only wakes it"
  "when notified","through Gná's arm, as a WAKE line in state/.wake-queue, naming PR, head, checks and the exact merge command","bin/agents/pr-seal.sh watch, one wake per (PR, head sha)"
  "the record","ONE Runes entry per seal naming the PR, its head and its merge commit","bin/records/runes-append.sh — carved by the seal, not remembered afterwards"
  "the brake","state/.seal-hold present means the seat merges NOTHING and says why","checked immediately before the merge, and again at watch"
```

**No merge on red or conflicted, under any flag.** The seal re-checks all six conditions at the instant of
the merge — a watch that said green an hour ago is not evidence now — and a refusal names the condition that
failed and stops. It never retries blindly. A worker never merges its own PR by this road (its one road is the author's road, 2026-12-05 below): the sixth condition's author
is the seat, and a worker that runs `seal` is refused by the one-open-PR and ownership checks it cannot pass.

The arm is Gná's: `watch` raises the word, the seat acts on it. A PR of this seat that was green and is then
superseded raises a new wake at a new head sha, and a wake already carried is never re-raised for the same
head — the flood brake this house has already paid for.

The tool is `bin/agents/pr-seal.sh` (`watch` · `seal <n>`); the law it enforces is this section.

## Appended 2026-11-06 — the delivery switch: a project may declare that its reviewer merges

**The Allfather's word, and it settles a contradiction this rule has carried since plan 203 §10:**
*"why aren't the heart reviewing all prs that comes in on the ymir repo and merging them … we have 3 prs
open."* The reviewer merges — on `zerwiz/ymir`, every PR that comes in, not only the seat's own.

**This is a declaration, not a mood, and it lives in one row.** `hodd/identity/projects.yaml` carries a
`delivery:` key per project:

```
delivery[2]{value,meaning}
  "operator-merges","DEFAULT. A PR is delivered when the Allfather merges it, by his own hand. Unchanged."
  "reviewer-merges","the project's reviewer merges, on a green, non-conflicting head, with a merge record — and the Allfather can revert, re-open a review, or withdraw the switch in one line."
```

**The six conditions are not replaced; they are re-owned.** A `reviewer-merges` project keeps every refusal
above — no merge on a red gate, on a conflict, on a missing review record, on an unverified claim, on a head
that moved after the packet, or on the reviewer's own authored work — and adds two of its own:

```
reviewer_merges[4]{rule,why}
  "the reviewer judges in a FRESH context and runs the gates itself","a claim read from a packet is not evidence; the tests run where the merge will land"
  "ONE Runes entry per merge, naming reviewer, reviewed sha, ruleset id, gate output, merge commit and the moment","a main that moved must be explainable without asking anyone"
  "the reviewer's identity can merge and cannot force-push, delete a branch, or administer","a reviewer that can rewrite history is not a gate"
  "the Allfather is told of every merge — MERGED with the record, or ASK with the question","the authority he keeps is the account, the veto, and the rule"
```

**Which projects have said so, and how to unsay it:** the row in `hodd/identity/projects.yaml`. Today
`ymir` reads `reviewer-merges` at his word; every project that does not name the key stays `operator-merges`.
Changing the row back is the whole withdrawal, and it takes effect at the next judgement.

**What this does not permit.** A reviewer that merges its own authored work (it is a reviewer, not an
author); a reviewer acting on a packet it did not read; a watch or a timer that merges without a judgement
(`bin/forge/review-watch.sh` asks, it never merges); and any merge whose record cannot be written — a merge
with no record is refused, because the record is what makes `main` explainable.

The doors are `bin/agents/eindri-review-spawn.sh --pr <url>` (seat the judge once per head),
`bin/forge/review-watch.sh` (the trigger), `bin/seat/lock-ask.sh` (the read-only agent's mouth) and
`bin/notify/mail.sh` (the word reaching him).

## Appended 2026-11-12 — two more roads: documents may land on main, and a batch ships once

This section amends §08.1 ("Exception: None") and the 2026-11-05 and 2026-11-06 sections above.
They stay as the record of what was law before. Everything not named here still leaves by PR.

### Road one: a push of documents only may land on `main`

The Allfather's word: *"documents should be able to push on main."* A one-line document fix
does not need a branch, a PR and a merge by his hand.

A push may land directly on `main` when **every file it changes** is a document by this exact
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

The Allfather's word: *"If multiple agents are sent out at the same time, it's much better to
merge the branches locally into one push, instead of one push per errand, so everybody is going
through the gates."*

When several errands are dispatched together:

1. Each errand's brief says `Delivery contract: mode=batch` (`bin/agents/erindi-brief.sh <id>
   <repo> --mode batch`).
2. Each errand commits on its own `eindri/<id>` branch, runs its own tests, leaves `git status`
   clean, records its work in the well, and acclaims `committed on eindri/<id> (not pushed)`.
   **It never pushes and never opens a PR.**
3. The helm gathers the batch with **one door**: `bin/forge/gather.sh <id…>` or
   `bin/forge/gather.sh --finished`. It makes one integration worktree from fresh
   `origin/main`, merges each branch there, and stops on a conflict, naming the branch and the
   files. The helm resolves the conflict in that worktree and runs `gather.sh --continue
   <batch>`.
4. The door runs the pre-push gates **once** on the gathered head, pushes **one** branch and
   opens **one** PR. The PR body lists every errand with its one-line acclaim.
5. The door records the batch in the well and appends `done: shipped in PR <url>` to each
   errand's status, so no errand is gathered twice.

The PR is still the Allfather's to merge, or the reviewer's where the project says
`reviewer-merges`. Nothing about who merges changes.

**A lone errand may still push its own PR** (`--mode direct-PR` or `no-mistakes`). The batch road
is for errands that run at the same time, where one push per errand would race `main` and
re-run the gates for each.

The how-to is `docs/features/gather-a-batch.md`. The tests are `.agents/tests/gather.test.sh`
and `.agents/tests/erindi-brief-batch.test.sh`.

**A batch merges with a merge commit, not a squash** (appended 2026-11-12). The Allfather asked *"why are we
always squash merging?"* A squash erases each errand's history and leaves git thinking the branches are unmerged.
`bin/forge/merge-method.sh` is the one place the choice is made: a head branch `yggdrasil/gather-*` or `gather/*`,
or a body saying it was gathered by `gather.sh`, takes `--merge`; every other PR keeps `--squash`.
`ship.sh`, `queue-warden.sh` and `pr-seal.sh` ask it. The fix note is
`docs/fixes/forge/2026-11-12-the-merge-method-follows-the-prs-kind.md`.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- 2026-11-28 — added "Who mends a pull request": the heart only, never another person's branch unasked.

## 2026-11-14 — the queue-warden is not a merger, so it asks nothing of the merge method

The paragraph above names three doors that ask `bin/forge/merge-method.sh` which flag a PR takes. One
of them no longer merges at all: the heart ruled on 2026-11-14 that `bin/forge/queue-warden.sh` is
**hygiene only** — cap five open PRs, flag the stale ones, re-cut a conflicting branch onto `main`
under a new name, never merge, never force (plan 290, section *P1 decided by the heart*). Its merge
road is gone from the file, and with it the `merge_flag_for_pr` call.

`ship.sh` and `pr-seal.sh` still ask it, so the rule above stands where a merge happens. The record
of what the warden used to do, and why it stopped, is
`docs/fixes/forge/2026-11-14-the-warden-stopped-merging.md`.

This also restates an older law it had been quietly breaking: **an agent opens the PR and stops.** A
laptop's clock merging into `main` under the operator's own GitHub login was never a delivery — it was
a decision nobody made.

## 2026-11-21 — if it passes the gates, it merges

At the Allfather's word, 2026-11-21: *"If it pass the gates. We merge. We need to update the rules."* And,
the same night, of his command hall: *"Everything merges!"*

This amends the sections above. It does not erase them (RULES/06). **A pull request whose gates are green is
merged.** No human seal is waited for. The gates are the seal. The narrow 2026-11-05 case (a seat seals its own
PR) widens to every PR in the house's repositories that meets the conditions below, whoever's agent opened it.

| Condition | The rule |
|---|---|
| **The gates** | every required check concluded SUCCESS (today `whole-tree`), no check is pending, and GitHub reports the PR `MERGEABLE` with no conflict |
| **The re-check** | the merger re-reads all of the above at the instant of the merge; a green from an hour ago is not evidence |
| **Who merges** | the heart's keeper (the merge door on the always-up machine), or an arm holder for its own PR, or the operator from his hall; never a worker merging its own branch except by the author's road (2026-12-05 below) |
| **Whose name** | the merge is made under the operator's own account; a merger that would merge under any other person's git identity refuses and says so |
| **The method** | a gathered batch takes a merge commit and every other PR a squash, as `bin/forge/merge-method.sh` decides; a squash carries a written body, so no co-author trailer publishes a private mailbox |
| **The record** | one Runes entry per merge, naming the PR, its head sha and its merge commit |
| **The brake** | `state/.seal-hold` on the merging machine stops every merge and says why; a PR labelled `hold` or marked draft is never merged |
| **Still never** | no merge on red, pending or conflicted, under any flag; no force-push; no local merge into `main` |

A red gate is the only human question that remains. On a red PR, the merger names the failing row, and the
operator decides: fix it, or merge anyway from his hall with an explicit second click.

What this replaces, in plain words: *"an agent opens the PR and stops"* and *"the Allfather alone seals merges"*
are retired for green PRs. Production deploys follow their own repository's road (Skíðblaðnir on the heart) after
the merge.

## 2026-11-21 — every PR is reviewed by Claude Opus, and an approval merges at once

At the Allfather's word, 2026-11-21: *"We need to have a claude opus review every pr. If its OK. He merges instantly."*

This sharpens the section above ("if it passes the gates, it merges"). Green gates are no longer enough on their
own: **every PR in the house's repositories is reviewed by the judge (except one merged by the author's road, 2026-12-05 below), and the judge is Claude Opus** (the figure
`forseti` in the home's `config/agents.yaml`: harness `claude`, model `opus`). The verdict is the seal.

| Step | The rule |
|---|---|
| **Who reviews** | the judge, spawned for every PR the moment it opens or changes head: by the seat that opened it, or by the heart's keeper for a PR no seat has claimed (a collaborator's included) |
| **What it judges** | the brief the PR answers, the diff, the house's rules floor, the gates' state, and the PR's identity and private-data wards |
| **APPROVE** | the judge merges **at once**, after re-checking at that instant that every required gate is green, the PR is mergeable, it is not on hold and its head is the head it approved. Merge method from `bin/forge/merge-method.sh`; a squash carries a written body; the merge is made under the operator's account; one Rune per merge |
| **NEEDS-REWORK** | no merge; the verdict's items go back to the PR's author (the errand's seat, or the collaborator) as one line each |
| **A red or pending gate** | no merge, even on approval; the judge names the failing row and waits for the next head |
| **The operator** | may still merge anything from his hall with an explicit second click |

## Who mends a pull request (2026-11-27)

For every agent, on every seat:

1. **Only the heart's judge mends.** Any other seat reviews and reports; it commits and pushes nothing to the pull request.
2. **Another person's branch is theirs.** No commit lands on it unless its author asked.
3. **A commit carries a GitHub no-reply address**, never a private mailbox.
4. **Write the `## CHANGE LOG` heading yourself** in every document you add, so nothing has to be mended.
5. Refused by `bin/forge/review-mend.sh`? That is the answer. Do not do the same thing by hand.

## 2026-11-28 — done means it has run live

At the Allfather's word, 2026-11-27 (*"so many things in our system never get to work … what do we need to do?"*),
answered with *"6 yes"*: a merged change is **delivered**, not **done**.

| Stage | What it means |
|---|---|
| **merged** | the gates passed and the PR is on `main` |
| **released** | the change is in a release that a seat's pin points at (`bin/engine/release.sh flip`) |
| **done** | it has run **live, on the machine whose role it serves, for a day**, with the proof recorded: the command that shows it working, its output and the date, appended to the change's fix note or feature page |

A worker's report, a PR body, a plan or a wake never says *done* for a change that has only merged or released; it says
which stage it reached. A test with stand-ins proves the code, not the house; only the live run proves the house. The
prior text of this rule stays as written above (RULES/06).

## 2026-12-05 — a worker pushes its branch and merges its own clean pull request

At the Allfather's word, 2026-12-05: *"we fix that. reviewers and pr workers need to be able to do that"* — and the
standing line on every errand since: *always push and merge*. Until now the fixed core said a worker never pushes and
never merges, the worker permission profile denied every merge road, and the result was a pull request waiting for a
hand that was busy elsewhere. This section opens **one** road and leaves the rest shut. Every other road stays shut.

- **Push.** A worker may push its own branch (`eindri/<errand>`) when its brief says so. A push to `main`, a force
  push, `--all`, `--mirror` and `--no-verify` stay refused by the profile and by `bin/gates/guards/branch-guard.sh`;
  nothing here touches them. A worker briefed `--mode batch` still commits and does not push: the helm gathers.
- **Merge.** A worker merges its **own** clean pull request through one door only:
  `bin/agents/pr-seal.sh own <n> --repo <owner/repo> --head <sha>`. The door refuses unless **all** hold, read again at
  the instant of the merge:
  - the registry grants it for that repository (`bin/forge/warden-policy.py author-merges`): the row's posture is
    `direct-PR`, or the row carries `author_merge: true`; `author_merge: false` refuses even a `direct-PR` row, and a
    repository the registry does not list is refused;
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
- **The one exception.** The seal section, the green-PR table and the judge section above name this road as their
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

## CHANGE LOG

- **2026-12-06** — the counsellor seat, at the Allfather's word (RULES/06 rewritten): the `RULES/*.md` row of the document road now says a rule edited in place goes by PR. Was: "the rules are append-only".
- **2026-12-05** — a worker seat, at the Allfather's word in its errand brief: added the author's road (ymir PR #1007).
  The seal section, its *who merges* row, the green-PR **Who merges** row and the judge section now name it as their one
  exception. Was: "A worker never merges its own PR", "never a worker, never a timer alone", "never a worker merging its
  own branch", "every PR in the house's repositories is reviewed by the judge".
