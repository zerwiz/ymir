# 50 — The home is pulled before and pushed after

**An edit to the home begins with a pull and ends with a push, through one door — and the records merge themselves.**

Written 2026-11-10 at the operator's word: *"before edits can happen in ymir home we need to pull first and push
directly after the edits. we are getting collisions too often."* Measured that hour on heimdall: one pull of the home
met **1,077 conflicts** (1,062 in a generated mirror that differed only by a timestamp, the rest in append-only
records); the next pull, minutes later, met two more; and one plan number was taken **three times** by three seats.
Rule 45 (*start on the latest*) said a base is fetched, not remembered — but the home had no door that did it, and
the box contract said "committing is not pushing", so commits sat local for hours while every other seat wrote on.

## The law

```
laws[6]{rule,why}:
  "BEGIN WITH A PULL","bin/vault/home-sync.sh begin fetches and merges origin before any edit; a stale home is how a number gets taken twice"
  "END WITH A PUSH","bin/vault/home-sync.sh ship commits the NAMED paths and pushes at once — a commit left local is a collision deferred, not avoided. This supersedes the box contract's 'committing is not pushing' for the home (append-only: that line stays as the record)"
  "A LOST RACE RETRIES, NEVER FORCES","when another seat pushed first, ship merges and retries (5 tries, jittered); it never force-pushes and never rewrites a pushed commit (Rule 45)"
  "RECORDS MERGE BY UNION","append-only files (the runes, every *.jsonl log, the plan index) carry merge=union in the home's .gitattributes, so two seats' appends merge without a person (Rule 06)"
  "GENERATED FILES ARE REGENERATED, NOT RESOLVED","a mirror its own door rebuilds (the assistant shelf from learn-home) carries merge=ours; the next run re-stamps it"
  "A REAL CONFLICT IS REFUSED WITH THE NAMES","when two seats changed the same lines of a hand-written file, the door aborts the merge, leaves the tree as it was, and names the files — never a silent pick"
```

## Branch or main?

**Main, directly.** The home is a single-owner data repository written by machines every few minutes; a pull request
per cron write would bury the operator in reviews and would *defer* collisions rather than prevent them. GitHub's own
guidance for automated writers on a shared branch is the shape above: short-lived local work, fetch-merge-push, retry
on a rejected push. The public repo keeps its delivery gate (every change by PR, the Allfather seals); the home does not
need one, because nothing in it ships to a user.

## When the home door is on

A fleet whose registry says `"home_door": true` has **one writer: the heart** (plan 126). The law above still holds;
the door changes who does the git. `begin` refreshes the seat's backup from the heart, and `ship` sends the named files
there. A write carries the hash it was read from, and a stale one is refused. A log is appended to and never merged.
With the heart down, writes wait in the seat's journal and are sent in order. A seat never commits or pushes its clone.

**The lock is for local work, never for the network.** The heart's tree has one writer lock, shared by the door and by
`home-sync.sh`. It is taken for a merge, a staging and a commit, and dropped before any fetch, push or retry sleep —
from `home-sync.sh` and from the hourly `home-sync-clock.sh` alike. A GitHub that hangs must cost a seat's write
nothing: held across the network, the lock stopped the door for 20.2 s and the canary's write timed out (2026-12-11).

## Numbers

A number (a plan, a rule, a ticket) is an allocation. Allocate it **after** `begin`, through its own door
(`bin/records/plan.sh next`, which refuses on a stale ledger), and `ship` the file that claims it in the same minute.
With the home door on, `bin/records/plan.sh new` asks the heart, which takes the number and writes the file in one act.

## Seated by

- `bin/vault/home-sync.sh` — the door (`begin · ship · status · setup`); `bin/vault/push.sh` is now a thin alias of
  `ship`, so every older caller pulls first without being repointed.
- Migration `.agents/migrations/0018-the-home-pulls-first.sh` — writes the marked merge-rules block into the home's
  `.gitattributes`, seats the `ours` driver, and ships it. Run by `ymir-install.sh`, `/updateymir` (Gróa) and
  `eir-doctor fix`, so every seat gets it on install and on update.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-11-20** — correction to the row "GENERATED FILES ARE REGENERATED, NOT RESOLVED": its last clause, "the next run re-stamps it", is superseded. Since PR #831 `learn-home.sh` no longer re-stamps a fact whose text is unchanged, so an unchanged night writes nothing; the fact keeps the stamp it was last written with. A conflict on that shelf is still resolved by `merge=ours`, and the next run rewrites only a fact whose text moved, then ships it itself through `home-sync.sh ship`.
- 2026-11-10 — review-mend: added missing heading for #636
- **2026-12-11** — an Eindri (errand heart-home-door): added *When the home door is on*, and the heart's role under *Numbers*, at the Allfather's word that the heart is the main data store (plan 126).
- **2026-12-11** — an Eindri (errand rework-1042-f1cba4d): *When the home door is on* now states the lock law — held for local work only, never across a fetch or a push. Why: on the heart the off-site push held it for 20.2 s and a seat's write could not be applied (the judge's item on pull request #1042).
