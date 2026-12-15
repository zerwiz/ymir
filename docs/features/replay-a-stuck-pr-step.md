# Replay a stuck pull-request step

> **Status: built.** The keeper runs it automatically when a voided verdict has waited past `YMIR_REPLAY_AFTER`
> seconds (default 1800).

## What it is

A pull-request step that has stopped — a stale judge claim, a voided approval, a judge that was never re-seated — is
moved forward by one door instead of by hand. `bin/forge/pr-replay.sh <pr> --repo <owner/name>` releases the judge's
claim, moves a voided verdict aside (never deletes it) and re-seats the judge once.

## What you need

- The pull request number and its `owner/name` repository.
- The state shelf (`YMIR_STATE_DIR`), where `.reviewed/` and `claims/` live.
- `gh` on PATH so the door can read the head unless you pass `--head <sha>`.

## The commands

```bash
bin/forge/pr-replay.sh 7 --repo owner/name
bin/forge/pr-replay.sh 7 --repo owner/name --head <sha> --project <clone>
bin/agents/pr-seal.sh hold                 # list the current seal hold, owner and expiry
```

## Limits

- A head is replayed **once**; a second run answers `already replayed` unless you pass `--force`.
- A voided `.acted` is moved to `.acted.aside-<stamp>`, never deleted.
- The replay marker is `state/.reviewed/<review-id>.<head>.replayed`.

## If it does not work

The door names the refusal (the claim could not be released, the spine refused to seat the judge, or the head could
not be read). Fix that line and run it again, or ask the arm holder.

## CHANGE LOG

- 2026-12-15 — written with plan 439 and `bin/forge/pr-replay.sh`.
