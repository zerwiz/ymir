# Every Telegram send passes the keeper's outbound guard; the judge's other items

**Date:** 2026-12-04 · **Component:** skirnir · **Law:** `RULES/08-delivery-gate.md`

## What was wrong

The judge found 4 faults at head `9bf69e37fb42`, apart from the merge conflict:

- `telegram.py` passed only `answer()`'s model reply through `keeper_out`. Three other sends left raw:
  the rate-limit notice, "Learned that chat …" and "Allowed …". So the claim that every reply is guarded was false.
- `keeper.py alert --kind <k> "<text>"` exited 2 with `unrecognized arguments`. argparse had already filled
  the optional positional `text` before it read `--kind`. `test_keeper.py` failed 1 of 8.
- `bin/agents/report_struct.py` answered no `--help`, so the whole-tree bin-help ward was red.
- The `mode-guard.sh` card's `run:` line named `src/app.py`, which is not a file, so the capability wards were red.

## What changed

- `telegram.py` now passes each of those three sends through `keeper_out`. `test_keeper.py` gains a row that reads
  every `sendMessage` and fails if one sends text that is not guarded. Mutation proof: removing one `keeper_out`
  makes that row fail.
- `keeper.py` parses with `parse_intermixed_args`, so the text may follow `--kind`.
- `report_struct.py` answers `--help` with one line (`bin/gates/help-line.py --write`, then the line was cleaned up).
- The `mode-guard.sh` card now names `bin/agents/mode-guard.sh` itself.
- Merged main (36cf1787d) and regenerated `bin/forge/INDEX.md` and `bin/gates/INDEX.md` with `bin/gates/inventory.sh`.

## Proof

`python3 systems/skirnir/tests/test_keeper.py`: 9 run, OK. `test_outbound_guard.py`: OK.
