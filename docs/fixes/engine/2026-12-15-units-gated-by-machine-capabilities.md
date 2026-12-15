# A machine capability gates a unit (2026-12-15)

**What broke (plan 444, P-0146).** A unit was seated by role alone, so a unit needing hardware a seat does not
have (a GPU, a meeting ear / voice engine) was enabled there and stayed failed.

### What changed

- `bin/engine/units.py`: an optional `capabilities:` field on a unit. The seat's capability list is
  `YMIR_UNITS_CAPABILITIES` (test seam), `$YMIR_HOME/config/machines/<host>/capabilities.yaml`, and its fleet
  registry row (`capabilities`, plus `gpu` and `ear`/`voice` derived from it). A seat lacking a capability skips
  the unit, turns an old copy off, and `units.sh check` names it.
- `.agents/config/units.yaml`: `ymir-voice-gate`, `snotra-detect` and `snotra-ear` declare `capabilities: [voice]`.

Test: `bin/engine/tests/test_units_capabilities.sh`. The remaining root step on the heart (`sudo systemctl
disable --now nvidia-persistenced`) needs the operator's sudo and stays named in the register.
