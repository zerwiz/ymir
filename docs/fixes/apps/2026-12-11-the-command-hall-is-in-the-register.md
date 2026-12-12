# The command hall is in the register

**2026-12-11.** Valaskjálf has its own repository, so Ymir needs a row to install it:
`bin/apps/apps.sh install valaskjalf`. It is `kind: service`, `contract: 1`, and has no `install_default`: a seat
gets it only when its operator asks. The how-to is `docs/features/raise-your-own-valaskjalf.md`.

Merge after the repository's first pull request: until then it has no `install.sh` and the installer refuses it.

**Proof:** `bin/apps/apps.sh list` names `valaskjalf`.

## CHANGE LOG

- **2026-12-11** — written by errand `valaskjalf-408` (pull request 1048); this CHANGE LOG added by forseti (the heart's PR loop) for RULES/06. Source: the PR body and plan 408.
- **2026-12-12** — restored by errand `valaskjalf-light` after the gather of #1048 was reverted: the repository's own pull request now carries `install.sh` and the whole hall with its history, so the row can land after it. The row gains `moved:`. Source: plan 408 part A.
