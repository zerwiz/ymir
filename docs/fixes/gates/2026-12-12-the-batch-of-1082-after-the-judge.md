# The batch of pull request 1082, mended at the judge's five items

**Date:** 2026-12-12 · **Component:** gates (pull request 1082, the judge's verdict on head `7d7a066b6`)

## What was wrong

- The batch carried pull request 1048, which was held: the app repository it registers was not merged, so
  `apps.sh install valaskjalf` refused.
- Three whole-tree wards were red on the batch and green on main. Live pages and a rule still named the retired
  board road. Two new files held a letter the language ward refuses. The dead-code ward could not see the House tabs'
  glob load, nor the script a person pastes into DevTools.
- `tests/test_nornir_queue.py` failed in a seat, whose `TMPDIR` is a seat state path the cron door refuses.

## The fix

- The merge of pull request 1048 is reverted on the batch. **To bring it back, revert the revert first**; merging
  the branch again brings none of its commits.
- The pages, the one-door rule and the mocks scan name the board road where it is now, or drop it.
- The regex is written with escapes, and the note spells the letter out.
- `dead-code.allow` names each file's consumer.
- The test makes its temp directory in `/tmp`.

## Proof

```
bash bin/gates/guards/docs-claims-guard.sh    # no row over main
bash bin/gates/guards/language-guard.sh       # no row over main
bash bin/gates/guards/dead-code-guard.sh      # no row over main
python3 tests/test_nornir_queue.py            # passes with a seat TMPDIR and with TMPDIR=/tmp
```
