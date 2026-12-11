# The well bridge runs from the pin, on every role that holds a well

**Date:** 2026-12-11 · **Component:** bridge (council ruling of 2026-12-11, item 2)

## What was wrong

- One seat's bridge ran as a transient unit whose script was in a worktree that no longer existed. It answered, and no
  restart could bring it back. A canary run had raised it from its own tree.
- The `heart` and `forge` roles did not owe the `mimir` unit, so those seats raised the bridge by hand from whatever
  tree called.
- Where the unit did exist, it could fail at every start with `no local engine under python3.12`: the unit's `PATH`
  has no `~/.local/bin`, where that interpreter lives.

## The fix

- `bin/bridge/mimir-bridge.sh` raises the pinned runtime's bridge whenever a pin is seated
  (`YMIR_BRIDGE_FROM_TREE=1` serves the calling tree, for testing the bridge).
- A bare interpreter name that is not on `PATH` is found in `~/.local/bin`; the unit template adds that folder.
- `bin/engine/autoboot-lib.sh`: `heart` and `forge` owe `mimir`, so `fleet-ensure.sh ensure` seats the unit.

## Proof

```
bash bin/bridge/tests/test_mimir_bridge_detach.sh
systemctl --user show -p ExecStart,ActiveState mimir.service
```

## CHANGE LOG

- **2026-12-11** — written by errand `council-fix-well-vault`.
