# Shared delivery checks: written once, adopted with one file

## What it is

A reusable GitHub Actions workflow that any of your repositories can call. It runs the secret scan over the whole
history and, on a pull request, asks for three things: a fix note, a filled summary, and no model or harness names.

## What you need

- A repository with GitHub Actions running.
- The public repository that holds the workflow (the default is Ymir's).

## Do it

1. Copy `.agents/assets/templates/delivery-caller.yml` to the other repository as `.github/workflows/delivery.yml`.
2. Commit it and open a pull request.

| Check | Refuses | Switch off with |
|---|---|---|
| secrets | a credential anywhere in the history | not switchable |
| fix note | no new note under `docs/fixes/` | `require-fix-note: false` |
| summary | nothing written under `## Summary` | `require-summary: false` |
| attribution | a maker name or AI attribution line in the body or a commit (RULES/53) | not switchable |

The same checks run by hand inside the repository: `bin/forge/shared-checks.sh --help`.

## Limits

- The checks are read from the named repository, never from the branch under review.
- A private repository whose GitHub billing has stopped Actions runs nothing; `bin/forge/local-ci.sh` is that road.
- Not yet run on GitHub from a second repository.

## CHANGE LOG

- **2026-12-14** — first written (plan 391, phase 3).
