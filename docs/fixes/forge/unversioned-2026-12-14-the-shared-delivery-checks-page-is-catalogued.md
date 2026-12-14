## forge · unversioned · 2026-12-14 — the shared delivery checks page is catalogued

### Why
PR #1216 added `docs/features/shared-delivery-checks.md` without a row in the feature catalogue, so the `weave`
case of the whole-tree gate failed: "features: shared-delivery-checks.md is not catalogued".

### Files
- `docs/features/_catalogue/entries/02-146-shared-delivery-checks.md`

### What
One catalogue row in the Delivery section beside the delivery queue, naming the workflow, the check script and the
how-to page.

### Verified
`bash bin/gates/guards/weave-guard.sh` no longer names the features page (the plan rows it still names come from the
local home layout, not from this change).
