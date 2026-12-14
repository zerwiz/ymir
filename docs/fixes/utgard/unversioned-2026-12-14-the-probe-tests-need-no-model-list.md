# The probe tests need no model list

**Date:** 2026-12-14 · **Component:** utgard · **Found by:** the whole-tree check on zerwiz/ymir#1230

## What broke

`tests/test_utgard_laws.sh` passed on a seat and failed 8 checks in CI. `box probe` names no model, so it asked the
machine's model list, which a bare checkout does not have.

## The fix

The test names its own model (`YMIR_UTGARD_BOX_MODEL`). Proven with an empty home: 30 of 30.
