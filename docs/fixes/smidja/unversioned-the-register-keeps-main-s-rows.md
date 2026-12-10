## smidja · unversioned · 2026-12-11 — the capabilities register keeps main's rows

The judge of #1028 (sixth round, head `2c78a5b85`): when main was merged in, `.agents/assets/agents/capabilities.md`
kept this branch's side and dropped main's 13 session-scanner rows, although `src/ymir_runtime/sessions/` is in the
tree. `bash bin/gates/registers.sh check` exited 1 (`capabilities.sh` STALE) on that head and 0 on main.

### What changed

- Main (with #1037) merged in again, and the register regenerated with `bash bin/gates/registers.sh generate`. Its
  diff against main now only adds the `factory` and `test_factory` rows.

### Proof

- `bash bin/gates/registers.sh check`: `inventory.sh` current, `capabilities.sh` current.

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator. Source: the judge's verdict on PR 1028, head
  `2c78a5b85`.
