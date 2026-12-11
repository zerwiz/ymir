# The first re-lock cuts nobody off

**Date:** 2026-12-11 · **Component:** vault (council ruling of 2026-12-11, item 12)

## What was wrong

No recipient had been declared, so the vault stayed locked to `age.key` alone. Declaring some machines and re-locking
would have taken the secrets away from every machine whose SSH key was not yet on GitHub. The first re-lock also
refused to start on a seat whose own SSH key was not yet a recipient.

## The fix

- While `age.key` opens the vault, a re-lock keeps it as a recipient. `--drop-legacy` ends that, once.
- The re-lock opens the old vault with any identity the seat holds, in the resolver's order.

## Proof

```
bash bin/vault/tests/test_vault_relock.sh      # 36 passed, 0 failed (fixture home, throwaway keys)
```

## CHANGE LOG

- **2026-12-11** — written by errand `council-fix-well-vault`.
