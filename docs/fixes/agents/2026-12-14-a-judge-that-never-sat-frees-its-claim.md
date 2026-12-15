## agents · unversioned · 2026-12-14 — a judge that never sat frees its claim

### Why

The judge claim is taken before the judge's seat is raised. A spawn that died in between left a claim no judge would
ever release, and every later judge of that pull request was refused (P-0093, P-0106).

### What changed

`bin/agents/eindri-review-spawn.sh`: a judge claim is released through `claim.sh release` (never deleted) when all of
this holds: it is this machine's claim, it is at least 10 minutes old (`YMIR_JUDGE_CLAIM_GRACE`), its errand has no
status record here, and herdr shows no seat for it. The judge is then seated. Anything unproven refuses as before.

### Test

`bash bin/agents/tests/test_review_stale_claim.sh`: released after the grace; kept inside the grace, with a standing
seat, with a record, and for another seat.

### Files

`bin/agents/eindri-review-spawn.sh`, `bin/agents/tests/test_review_stale_claim.sh`
