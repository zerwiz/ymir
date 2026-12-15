## gate · unversioned · 2026-12-15 — the candidate fixes integration: unique gates and green suite

### Why
Merging the fourteen root-cause fix plans and the r2 candidate exposed integration faults: five plans added
gates numbered 9354–9356, two generated-register tests were unowned and several tests had no gate, the Sága
head grew over its 60-line / 8 KiB budget, and three new scripts guessed the home path. Plan 444 changed
Gróa's exit contract while `tests/core/test_groa_reason.py` still expected the old exit 4 for a reported
owed surface.

### What changed
- Renumbered the colliding gates from plans 436/438/439/440/441/445/448 and r2 additions into free numbers
  9362–9384, with every reference updated and `bin/gates/INDEX.md` regenerated.
- Assigned the unlisted tests to gates (including one new gate `9385-hlidskjalf-graphics-and-rest.sh`) and
  removed the five now-gated entries from `ungated-tests.txt`; removed duplicate test ownership from 9363.
- Fixed the home guesses in `build-cache.sh`, `lane-hold.sh`, `secrets_perms.py` to use the one resolver.
- Compacted the head's LANDING block and the well to fit the head budget, and updated the governed asset.
- Routed the candidate's new GNU-only calls through portable forms so the count does not rise above main.
- Updated `test_groa_reason.py` to plan 444's failed-mend contract and fixed the fixture path in
  `test_smoke_no_speech_seat.sh`; excluded generated INDEX rows and the to-do gate name from the mocks scan,
  and made the config scan skip test fixtures for the path class.

### Files
See the candidate branch commit.

### Proving it
`bash bin/gates/ci-verify.sh` under `bin/agents/build-nice.sh`; `bash bin/gates/tests/test_every_test_runs.sh`;
`python3 bin/gates/checks/portability-ratchet.sh check`; `bash bin/time/tests/test_saga_head.sh`.

## CHANGE LOG

- 2026-12-15 — fix-candidate-2026-12-15: merged-plan integration fixes and unique gate numbers.
