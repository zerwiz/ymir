# The problem register — every fault recorded, owned and guarded

## What it is

When a fault is only described in a session, someone finds it again later. The problem register is one file per
project in your home, `hodd/reports/problems/<project>.md`, that records each fault as a row a machine can act on.

Each row holds:

- what is wrong
- the one command whose output proves it
- the seat that owns it
- its state: `open`, `doing`, `fixed`, `guard` or `retired`
- the plan that fixes it
- the check that stops it coming back

`bin/records/problem.sh` is the only way to write a row.

## What you need

- A home (`$YMIR_HOME`) that the home door (`bin/vault/home-sync.sh`) can write.

## Do it

File a fault in the same turn you find it:

```bash
bin/records/problem.sh add ymir --what "the drain drops a truncated wake" --evidence "bin/gates/checks/wake-drain-check.sh" --owner <seat> --plan 425
```

Move it once it is fixed and guarded:

```bash
bin/records/problem.sh move ymir P-0025 --by <seat> --state guard --guard bin/gates/checks/wake-drain-check.sh
```

Check that the register is whole:

```bash
bin/records/problem.sh check ymir
```

## What it refuses

| You try | It answers |
|---|---|
| a row with no evidence | refused: a rumour is not a row |
| a row with no owner | refused: the row is not filed |
| an id already in the file | refused: an id is never reused |
| `state=guard` while guard is `none` | refused: name the check that goes red |
| a move on an id two rows carry | refused: the move would be a guess |

## Limits

- The door adds rows and moves states. It never deletes a row: a row is `retired`, never removed.
- `check` reports faults that a hand edit left behind. It does not repair them, because that would rewrite a record.
- Each write runs one home-door window (`begin`, then `ship`). On a seat behind the heart's door, the ship is queued
  until the heart answers.

## CHANGE LOG

- **2026-12-14** — errand plans-424-425-c: page written with the door `bin/records/problem.sh` (plan 424).
