# Eir: every owed surface has a route (2026-12-15)

**What broke (plan 444, P-0147, P-0148).** Eir's `safe`/`ask`/`never` classes say how risky a mend is, not who
owes it. An `ask` or `never` surface stayed owed for ever, so Gróa exited 4 every night and the night was never
clean. `hnoss` was classed `safe` but its only fault was a missing npm package the safe mend may not install.

### What changed

- `bin/agents/eir-doctor.sh check --contract` fails any owed surface with no unattended mend, no decision row in
  the ledger and no `declared_off` for this machine (`$YMIR_HOME/config/machines/<machine>/surfaces.yaml`). A
  surface owed more than 24 hours with no ledger row opens one decision with the recommended answer filled in.
- `bin/agents/surfaces.py` and `.agents/config/surfaces.yaml`: an optional `needs: npm:<package>` column. `hnoss`
  declares `needs: npm:open-design-mcp`. The safe mend never installs a package: it names the installer door and
  leaves the surface owed; a named mend runs the installer door and then the mend.
- `bin/agents/groa-verdict-lib.sh` and `bin/agents/groa-update.sh`: Gróa's exit code is what Gróa did. A night
  that mended what it could and reports the rest (`groa-update: done — every mend ran; reported: …`) exits 0;
  only a failed mend (`eir: could not mend …`) or a stopped step exits 4.
- `housewatch` joins Eir's register and has its own check and mend (P-0046).

Tests: `bin/agents/tests/test_eir_contract.sh`, `bin/agents/tests/test_groa_verdict.sh`.
