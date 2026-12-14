# The pull-request road reaches a second forge (Forgejo)

**Date:** 2026-12-14 · **Component:** forge (`bin/forge/forge_road.py`)

## What was wrong

Every door that opens, reads, judges or merges a pull request called `gh` and assumed `github.com`: in the calls,
in the pull-request URL patterns (`/pull/<n>`) and in the reading of a remote URL. A repository moved to a Forgejo
forge would have dropped off the road: no verdict comment, no seal, no wake.

## The fix

- `bin/forge/forge_road.py` answers the house's `gh` commands for a Forgejo repository through its API, in gh's
  own shapes. The repository's remote URL chooses; the forge hosts are named only in the home
  (`config/forges.yaml`). Without that file every call is GitHub's, as before.
- The doors source `bin/forge/forge-lib.sh`, which puts `bin/forge/road/gh` first on their PATH. A smith's shim
  keeps its refusals on both forges. `smith-bin/tea` is an allow list: a noun followed at once by a reading or
  opening verb reaches `tea`; everything else is refused, whatever alias or flag order spells it.
- A head's status rollup holds one row per context, the newest, as GitHub's does.
- The URL and remote patterns accept any host and `/pulls/<n>`.
- `bin/engine/tea_ensure.py` installs the pinned, checksum-verified `tea`, with no credentials. Eir has a `tea` row.

## Proof

`python3 bin/forge/tests/test_forge_road.py`: a stub Forgejo, a stub `gh` and the real `pr-open.sh`.

## Not carried

GraphQL (the "body edited since it was judged" signal reads empty on Forgejo: use `--force` to judge the same head
again), `gh workflow` and `gh run`. A repository with no status check on a head stays "pending" at the seal, as on
GitHub.

## CHANGE LOG

- 2026-12-14 — Eindri `forgejo-switch-prep-2`: written with the change (the Forgejo switch preparation).
- 2026-12-14 — Eindri `forgejo-switch-prep-2`: after the review, the `tea` allow list, the status rollup, and the
  remaining `github.com`-only remote and URL parsers (landing, identity, claim, seat audit, branch warnings, reports).
