# The judge merges — every PR reviewed, an approval merged at once

## What it is

Every pull request in the house's repositories is reviewed by the judge (the figure `forseti`, set in your
home's `config/agents.yaml`). When the judge approves and every gate is green, the PR is merged at once. When
the judge asks for rework, the items go back to whoever opened the PR — and, on the machine that keeps the
merge door, a local worker is seated to fix them at once. The next head is reviewed again.

The law is RULES/08, its two sections appended 2026-11-21.

## What you need

- `gh` signed in as one of your own logins: `github:` in `hodd/identity/operator.yaml`, else its `aliases`
  (`bin/forge/warden-policy.py operator-logins` prints them). Any other login is refused.
- Your repositories listed with a `git:` block in `hodd/identity/projects.yaml`, and a local clone named by
  `local_clone` or `repo` for each one the judge should read.
- Only **kept** repositories are judged: one owned by your login, or one marked `keep: true` in its `git:` block
  (an organisation's repository). `keep: false` leaves even your own alone. An upstream you only track is
  never judged, commented on or merged. `bin/forge/warden-policy.py kept` lists them.
- The judge's harness CLI on at least one developer seat. The machine that keeps the watch may lack it; it
  then hands each review to a developer seat.

## The commands

```bash
bin/forge/review-watch.sh --keeper --dry-run   # what the keeper would seat or hand off now
bin/forge/review-watch.sh --keeper             # one pass: carry out verdicts, seat or hand off judges
bin/forge/judge-merge.sh sweep --dry-run       # what each written verdict would do
bin/forge/judge-merge.sh act pr-owner--repo-42-review   # carry out one review's verdict
bin/forge/rework-spawn.sh 42 --repo owner/repo --dry-run  # who the rework would seat, and its brief
bin/forge/rework-spawn.sh 42 --repo owner/repo            # seat that worker now (the judge's own item list)
bin/forge/judge-carry.py <clone> <approved> <head> <base> # may an approval carry to a newer head
bin/agents/pr-seal.sh seal 42 --repo owner/repo --head <sha>   # the one merge door the judge uses
bin/model/agent-model.sh forseti --explain     # which model the judge gets on this seat
```

The keeper runs on the review clock (`review-watch` in `.agents/config/units.yaml`, every 3 minutes). On the heart
it is the default road; elsewhere set `YMIR_REVIEW_KEEPER=1`.

## What happens to a verdict

| Verdict | Gates | What happens |
|---|---|---|
| APPROVE | all green | merged at once: squash with a written body (a gathered batch takes a merge commit), pinned to the approved head, one Rune |
| APPROVE | red | no merge; one comment names the failing check; the next head is reviewed again |
| APPROVE | pending | no merge yet; one comment; the door schedules its own retry (a transient user timer, one attempt at a time, bounded per head), and the same approval merges when the gate turns green |
| APPROVE | head moved, only a clean merge of the base branch or `## CHANGE LOG` lines since | the approval carries: the new head merges when its gates are green |
| APPROVE | head moved, anything else | no merge; the new head is reviewed |
| APPROVE | no `judged-head:` line in the report | no merge; an approval must name the head it read |
| NEEDS-REWORK | any | one comment with the items; the opener's arm holder is told (arm wire and its pane), and a **local worker is seated at once** on the pull request's own branch — bounded, so at most three workers per pull request, counted across heads. If a rework errand is already live on it, the items go to that errand's inbox instead and the verdict is held, unsettled, for the next pass |

## The fix step: a rework is answered on this machine

A rework used to wait for a person: the verdict woke a seat, and somebody had to start a coder errand. Now the
door that carries out the verdict also **seats the worker** (`bin/forge/rework-spawn.sh`, run by `judge-merge`
as soon as a head is judged NEEDS-REWORK).

- The worker gets the judge's items **verbatim**, on the pull request's own branch, `mode=local-only`, so it
  pushes to that branch and opens no second pull request. Its brief is written before it is seated; running the
  door with `--dry-run` prints the brief's path, the return address and the exact launch line instead of seating.
- It is cut from the repository's own clone, never from the pin's release folder (which is not a git tree).
- **At most three workers per pull request**, counted across heads: each push makes a new head, so a bound per
  head would never stop. At the fourth the door says so and stops — a rework that cannot converge is a fault to
  read, not a wheel to spin. `--max <n>` moves the bound, `--force` seats past it once.
- A second call for a head that already has a worker waits for that worker's push.
- **A live worker is handed the new items, not a silent verdict.** While any rework errand for that pull request is
  still live — whoever seated it — the door seats nobody: the new head's items go into that errand's inbox, once per
  head, and the door answers `held` (exit 3). `judge-merge` then leaves the verdict **unsettled**, so the next pass
  tries again. (It used to answer 0, and the verdict was settled with the items delivered to nobody.)
- The worker answers this machine's arm holder (`--reply-to arm:<machine>`): its report reaches the wake queue,
  never an input box. A seat that would rather answer on the pull request itself sets
  `YMIR_REWORK_REPLY_TO=issue:<owner>/<repo>#<n>`.
- **The switch is `YMIR_AUTO_REWORK=off`** in the environment that runs the keeper: the verdict, the comment and
  the arm's notice still happen, and no worker is seated. Unset or `on` is the default.

A worker's push makes a new head, that head is judged on the next pass, and an approval merges it — the loop
closes without a person in it.

## Limits

- `state/.seal-hold`, a `hold` label or a draft stops every merge.
- One judge runs at a time on a machine; the rest are handed to developer seats.
- The fix step is best effort and never hides the verdict: if it cannot seat a worker (the bound, no clone, a
  spawn refusal) the door says so in its own output and the items stay on the arm holder's queue for a person.
- One head gets one judge: every road (an errand's `done`, the keeper) shares the marker
  `state/.reviewed/pr-<owner>--<repo>-<n>.<head>`.
- A hand-off nobody acts on expires after `YMIR_REVIEW_HANDOFF_TTL` seconds (default one hour) and is handed on again.
- The seal retry is a user timer per head: the unit name carries the review, the head and the attempt (systemd refuses
  a name it has already loaded, which is why a fixed name died after one hop), a retry already waiting is not
  scheduled again, and a refusal is printed rather than swallowed. `YMIR_SEAL_RETRY=off` turns it off.
- You can still merge anything from your hall yourself.

## If it does not work

- `wrong identity` — `gh api user` is not one of your logins. Sign in as yourself, or add `github: <login>` to
  `operator.yaml`. The refusal is settled quietly; nothing is said on the PR.
- An organisation's PR is never judged — mark its row `keep: true` in `projects.yaml`.
- `no local clone … is named in the registry` — add `local_clone:` to that project's row.
- `rework-spawn: … is not a git working tree` — the fix step was pointed at the pin's release folder; set
  `YMIR_REWORK_PROJECT` to the repository's clone.
- `rework-spawn: … has been sent to a worker 3 time(s)` — the bound was reached; read the PR yourself, then
  `--force` one more attempt or fix it by hand.
- The judge never starts on a machine — `command -v claude` is empty there; the keeper hands off instead. Check
  `bin/fleet/arm-send.sh --who` for a developer seat holding the arm.

## CHANGE LOG

- 2026-12-10 — the seal retry is per attempt with a waiting-guard and says its refusal; a live rework errand is handed the new head's items in its inbox and the verdict stays unsettled (`held`, exit 3). Source: the judge's verdict on PR 1037, head b998392bd.
- 2026-12-05 — the fix step refuses when no local clone of the pull request's repository is named, rather than seating a worker in the door's own tree.
- 2026-12-04 — the NEEDS-REWORK row names the fix step: a local worker is seated on the pull request's own branch, at most three per pull request across heads, and `YMIR_AUTO_REWORK=off` is the switch.
- 2026-11-21 — kept repositories, the operator's own login, one head one judge, and the approval that carries over a base merge or change-log lines.
- 2026-11-21 — first written: the judge reviews every PR head, and an approval on green merges at once (RULES/08).
