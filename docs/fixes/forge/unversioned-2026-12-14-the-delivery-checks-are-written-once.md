# Forge: the delivery checks are written once, and the delivery keeper states its autonomy

**Plan 391, phases 2 and 3.** 2026-12-14.

## Why

Plan 391 asks that a new repository adopt the shared Actions with one file, and that the keeper's charter state its
autonomy level. Each repository wrote its own checks, and the delivery keeper's card named no level.

## What changed

- `.github/workflows/shared-delivery.yml`: a reusable workflow (secret scan, fix note, summary, attribution).
- `.agents/assets/templates/delivery-caller.yml`: the one file a repository copies.
- `bin/forge/shared-checks.sh`: the three pull request checks; attribution uses the one matcher, `maker-names.py`.
- `.agents/agents/delivery-keeper.md`: an *Autonomy* section.

## Proof

`bin/forge/tests/test_shared_checks.sh`, 11 checks. Not run on GitHub from a second repository.
