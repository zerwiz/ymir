# The gather's feature page names the empty-batch refusal

**Date:** 2026-12-04 · **Component:** forge

## What was wrong

The gather now refuses a batch that changes nothing against the base (exit 4), but its feature page and its catalogue
row said nothing of it, so the only place the operator could learn the new exit code was `gather.sh --help`
(RULES/14: a user-facing change carries its page).

## The change

`docs/features/gather-a-batch.md` gains a section *When the batch changes nothing*, a Limits bullet and a dated CHANGE
LOG line. The catalogue entry `docs/features/_catalogue/entries/02-112-gather-a-batch.md` names the refusal, so the
woven `FEATURES.md` row does too. No code changed.

## Proof

`bin/gates/guards/features-guard.sh` and `bin/records/weave-features.sh --check` are green.
