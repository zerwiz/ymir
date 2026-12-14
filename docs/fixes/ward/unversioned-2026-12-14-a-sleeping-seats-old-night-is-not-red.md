## ward · unversioned · 2026-12-14 — a sleeping seat's old night is not red

### Why

A seat that sleeps cannot run a night while it is off. The renewal check and the nightly contract read the old
record as a timer that stopped.

### What changed

On a seat the fleet registry marks `"intermittent": true`, `bin/agents/groa-agent/renewal-check.sh` and
`bin/ward/contracts.d/10-nightly-renewal.sh` no longer go red for age alone. A failed night is still red. An
always-on seat keeps both rules.

### Test

`bash bin/agents/tests/test_renewal_night.sh` and `bash bin/ward/tests/test_contracts.sh`
