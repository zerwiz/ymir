# The pull request road speaks to a second forge

**Date:** 2026-12-14 · **Component:** forge (`bin/forge/forge.py`, `bin/forge/forge-bin/gh`, `bin/forge/forge-lib.sh`)

## What was wrong

Every pull request door called `gh`. A repository moved to Forgejo could not be opened, judged or merged by the
house. Several doors also read `github.com` out of remote and pull request URLs.

## The fix

- A `gh` dispatcher answers a call on the forge that holds the repository. GitHub calls go to `gh` as before.
- The doors put it on PATH. It stands behind the smith shim, so the shim's refusals hold on both forges.
- URL and remote parsing takes any host, and `/pulls/<n>` as well as `/pull/<n>`.
- The operator's login is read per repository, from the forge that holds it.
- The delivery queue no longer skips a project whose registry host is not GitHub.
- `tea` is installed pinned and checksum-verified (`bin/engine/tea_ensure.py`), with no login.

## Proof

`bash bin/forge/tests/test_forge.sh` drives the real doors against a stub forge on loopback: 33 passed.
No live Forgejo was called.
