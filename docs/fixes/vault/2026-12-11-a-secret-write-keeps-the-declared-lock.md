# A secret write keeps the declared lock

**Date:** 2026-12-11 · **Component:** vault (pull request 1043, the judge's two items)

## What was wrong

`hodd-set.sh` sealed every write to `age.key` alone whenever `age.key` was readable. One secret write after
`vault-relock.sh --relock` dropped every declared SSH key, so the re-lock was undone. After `--drop-legacy`, a write from
a seat that still held `age.key` let the retired key back in and cut off every seat that opens the vault by SSH.

The new `mimir.sh grade --no-documents` flag had no test.

## The fix

- Once the home declares its recipients (`config/vault-recipients.yaml`), every write seals through
  `vault-relock.sh --recipients`. That set keeps `age.key` only while it still opens the vault. `age.key` alone seals
  only a home that declares no recipient.
- `bin/records/test_mimir_grade_documents.py` grades a throwaway home with one old document that declares
  `superseded_by:`. With `--no-documents` nothing moves or is reported; without it the document moves to
  `hodd/reference/`.

## Proof

```
bash bin/vault/tests/test_vault_relock.sh             # 42 passed, 0 failed; the old reencrypt fails 3
python3 bin/records/test_mimir_grade_documents.py     # OK; fails when the flag is ignored
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1043: written with the fix. Source: the judge's
  rework comment on head `476b7037a`; the vault test was carried from the stalled rework errand `rework-1043-476b703`.
- **2026-12-11** — forseti: the grading test runs in a gate of its own
  (`bin/gates/checks.d/0557-well-grades-documents-once.sh`), so CI proves it and not only this note.
