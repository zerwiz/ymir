# Claim check: a "pushed" or "merged" message carries its proof

This page explains the note you may see at the end of an agent's reply.

## What it is

When an agent's reply says work was committed, pushed, merged, landed or shipped, the sending machine looks for the
named commit in git and on its remote. Every pull request link is asked of GitHub. The answer is added to the message:

`[claims checked by the sending machine: fc8ddaa0b1 NOT FOUND (in none of: owner/repo)]`

## The verdicts

| Verdict | Meaning |
|---|---|
| on the remote | The commit is on a remote branch. |
| LOCAL ONLY | The commit exists here and has not been pushed. |
| NOT FOUND | No repository that was checked holds it, or GitHub has no such pull request. |
| open, merged, closed | The pull request's state on GitHub. |
| unchecked | The remote or GitHub was not asked. It proves nothing either way. |

## Where it runs

The reply door (`bin/agents/reply.sh`) and the fleet send (`bin/fleet/arm-send.sh`). It marks a message and never
holds one back.

## By hand

`bin/agents/claim_check.py check "pushed <commit>"` exits 0 when borne out, 1 when not, 3 when unchecked.

It looks in the repository you stand in, the runtime tree, and every path in `YMIR_CLAIM_REPOS`.

## CHANGE LOG

- **2026-11-28** — written with the change it describes.

## 2026-12-03 — the judge sees the result, and a PR body is read back (plan 387, phases 2 to 4)

- **The judge's inputs are fixed.** It reads the request, the diff against the merge base, the checks it runs itself
  and the rules on `main`. It never reads the worker's report, status, notes or plan.
- **A void approval merges nothing.** `bin/forge/judge-merge.sh` voids an APPROVE in three cases: its report cites the
  worker's report or status; the PR carries worker notes (`REPORT.md`, `PLAN.md`, `NOTES.md`, `brief.md`,
  `.eindri/`); or the judge's own run output shows a failure. The PR gets one comment saying why, and a fresh judge
  looks again.
- **A PR body is read back.** `bin/forge/pr-open.sh` fetches the body it just wrote and compares it. A mismatch or an
  empty body exits 4 and is said loudly, and the PR still stands.
