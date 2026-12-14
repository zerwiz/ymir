# The freshness ward's page is catalogued

**Date:** 2026-12-14 · **Component:** ward · **Found by:** the features guard, on the first push of plan 426

## What broke

The freshness ward shipped with its page, `docs/features/the-freshness-ward.md`, but the page had no row in the
feature catalogue. The features guard refused the push because the page was uncatalogued.

## The fix

The page now has a row: `docs/features/_catalogue/entries/00-114-the-freshness-ward.md`, in the
core-install-run-operate section, next to the trouble panel. The woven `FEATURES.md` carries it.

## The test

`bin/gates/guards/features-guard.sh` reads "every feature page is catalogued, and the woven catalogue is current".
The ward itself is proven by `bin/ward/tests/test_freshness.sh` (see the ward's own note of the same date).

## CHANGE LOG

- 2026-12-14 — written with the catalogue row (plan 426, errand plan426-freshness).
