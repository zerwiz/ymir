# Gates: the capabilities register renders in one pass (P-0163)

**2026-12-15 — plan 448 / P-0163.** The capabilities gate forked a shell for every door row and a `python3` for every
runtime module. `strace` counted 17,233 process creations for one `bin/gates/capabilities.sh --check`, and box-watch
measured 850 to 4,448 new processes a second (463 % of a core) on every pre-push.

### What changed

`bin/gates/capabilities.sh` now hands the register rendering to one embedded Python pass: it reads the inventory map,
naming blob, tracked test blob, door headers and runtime module docstrings once, with no process per item. The rendered
register and every fragment are byte-identical to the old output (checked against the previous generator on the same
tree). `--check` now takes ~1.1 s instead of ~21 s.

### Test

`bin/gates/tests/test_fork_budget.sh` (`capabilities` row: 11 forks at N=4 and N=40); `bash bin/gates/capabilities.sh
--check` → current (94 door rows); `bash bin/gates/tests/test_capability_cards.sh` passes.

### Files

`bin/gates/capabilities.sh`, `.agents/assets/agents/capabilities/`
