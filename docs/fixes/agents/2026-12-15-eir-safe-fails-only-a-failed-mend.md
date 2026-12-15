# agents · 2026-12-15 — Eir's safe run fails only when a safe mend failed

`bin/agents/eir-doctor.sh fix --safe` ran every fifteen minutes on the heart and failed every
time, because any surface still broken (including ones the operator owes as `ask`/`never`) made
the exit code 1. Two surfaces also kept failing their safe mend: `hnoss` needs a network npm
install, and `runtimepin` is blocked by an UNREGISTERED unit or a pin commit that is not on
origin — neither is a safe unattended mend.

### What changed

| file | change |
|---|---|
| `bin/agents/eir-doctor.sh` | `fix` exits 1 only when an attempted mend failed (`FAILED`) or the mail desk is unconfigured; owed `ask`/`never` rows are printed and exit 0. A safe-class surface that is blocked by an operator choice (`surface_unmendable`: currently `runtimepin`) is reported as `owed ... (never)` and never attempted or counted as a failed mend. |
| `config/surfaces.yaml` | `hnoss` is risk `ask`, matching its own why: seating the launcher is safe, installing the missing npm package is a download that asks. |
| `bin/time/nornir-job-doctor.sh` | The daily job fails only when a `safe` surface is still broken (or Eir printed no owed rows); otherwise it prints `state=owed` with the count and exits 0. A desktop that cannot open is still reported in the row and rune. |
| `bin/agents/tests/test_eir_register.sh` | `fix --safe` is asserted to exit 0 when only owed surfaces remain. |

### Proof

```
bash bin/agents/tests/test_eir_register.sh
bash bin/agents/tests/test_groa_verdict.sh
```

`test_eir_register.sh`: 20 passed, 0 failed. `test_groa_verdict.sh`: 23 passed, 0 failed.
