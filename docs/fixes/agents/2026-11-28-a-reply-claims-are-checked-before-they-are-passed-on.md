## agents · unversioned · 2026-11-28 — what a reply claims is checked before it is passed on

### Why
A peer reported a commit as committed and pushed when nothing new had been pushed. The errand's terminal act already
checks its record; a reply and a fleet send carried the claim unchecked.

### What changed
`bin/agents/claim_check.py` looks for every claimed commit on a remote branch and asks GitHub about every pull request
link. The reply door and the fleet send append the verdict to the line they carry. The message is always delivered; a
claim that could not be asked is marked unchecked, never passed.

### Files
- `bin/agents/claim_check.py`
- `bin/agents/reply.py`
- `bin/fleet/arm-send.sh`
- `bin/agents/tests/test_claim_check.sh`
- `docs/features/claim-check.md`

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
