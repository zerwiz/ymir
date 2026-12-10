## seat · unversioned · 2026-12-10 — one answer for a pinned extension home, whichever road named the pin

PR #1025 and #1024 (already on main) mended the same fault in `bin/seat/valknut-load.sh`: a worktree with no extension
tree of its own was called a second copy because the loader looked at the pin's tree. They mended it two ways, and the
branch no longer merged.

### What changed

- The merge keeps one rule: the worktree question always reads `$ROOT/.pi/extensions`, and any `PI_EXT_SRC` that is not
  that path counts as a pin. Main's version only knew a pin found by `arm_pin_dir`, so a pin named through `PI_EXT_SRC`
  (the road `bin/seat/tests/test_ext_home_pinned.py` drives) still read as `shared-copy`.
- The `PI_EXT_FROM_PIN` flag main added is gone; nothing reads it any more.
- A pinned worktree's serving tree stays the pin, the tree pi really loads.

### Proof

`python3 bin/seat/tests/test_ext_home_pinned.py` passes (it failed on main's version: `'shared-copy' != 'shared'`);
`python3 bin/seat/tests/test_agent_links.py` passes; `bash bin/seat/valknut-load.sh --ext-home` in a sparse worktree on
the heart answers `shared`, serving the pin.

## CHANGE LOG

- 2026-12-10 — written by the heart's PR loop (forseti), resolving the merge of main into PR #1025.
