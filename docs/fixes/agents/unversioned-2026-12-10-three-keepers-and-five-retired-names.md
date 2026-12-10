## agents · unversioned · 2026-12-10 — three figures the audits called for, and five cards retired into aliases

The measured agent audits found three kinds of work with no owner (rework of pull requests, mending a live seat,
releases) and several cards nobody was seated as.

### What changed

- New cards: `delivery-keeper`, `fleet-mender`, `release-keeper`. Each states its craft, inputs, outputs, gates,
  road and lane. Their Norse names are proposed (Magni, Hlíf, Iðunn) and marked unsealed.
- `galdr` is now an alias of `sindri`; `kvasir` of `huginn`; `vor`, `syn` and `groa` of `fleet-mender`. No card
  is deleted and every skill stays. `.agents/roles.yaml` has an `aliases:` table, read by `eindri-role.sh` and by the
  engine's dispatcher. A seat whose private roster lacks the three new figures cannot dispatch them until it lists them.
- `forseti-reviewer` may run what its review contract asks for: the tests, the gates, `gh pr view|diff|checks`,
  `git fetch`. Edit and write stay denied.
- `compliance-check.sh` now checks that the galdr skill has an owner, not that the card is a copy of the skill.
- The harness agent folders are linked by `bin/seat/valknut-load.sh`: 28 cards.

### Proof

`bin/agents/eindri-role.sh for vor` answers `fleet-mender`; `compliance-check.sh` is green.

## CHANGE LOG

- 2026-12-10 — written with the errand that built the figures the agent audits called for.
