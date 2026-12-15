## fleet · unversioned · 2026-12-15 — the power-cap door resolves its home, and its test waits for the measurer

PR 1283's `whole-tree` gate was red on two wards, and the branch conflicted with main.

- `defaults-guard-seat-paths`: `bin/fleet/power-cap.sh` fell back to a guessed home path when the resolver gave
  nothing. It now takes the home only from `ymir_home_root` (`bin/vault/hoard-lib.sh`).
- `readme-claims`: the page and its catalogue entry name the home's `config/power-cap.yaml`, which the repository
  does not ship. It is listed in `docs/README-claims.waived` with the other operator files the home holds.
- `test_governor_cap_note.py` failed one run in three on this machine: it bumped the energy counter 50 ms after
  launch, sometimes before the measurer had read it. The window is now 1.2 s and the bump lands at 0.6 s (6 of 6
  green).
- The catch-up with main: `room_measure.py` keeps both main's heat window and this branch's power cap (each a new
  function, and both fields in the report); `eir-doctor.sh` keeps main's surface list with `powercap` added.

Test (after the merge): power cap 24/0, room and governor 56/0, governor cap note 10/0 (six runs), readme claims 0
missing paths.
