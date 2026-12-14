# The lean house: a watch for memory leaks and waste

**What it is.** The box watch (`bin/ward/box-watch.py`) already runs every minute on every seat. Every five minutes it
now also writes down who holds the memory and the CPU, and it says so once when a program grows, burns or sits in swap
without reason. It adds no new daemon. It never stops anything.

**Why it exists.** On 2026-11-14 a box ran out of memory and stopped answering for 45 minutes. On 2026-12-10 one app
held 410 MB and burned 11 % of a core for an empty room. Nobody noticed either until someone looked by hand. The watch
saw the machine's totals, but not who owned them, and not growth over time.

## What it records

Each sample appends one JSON line per program, unit and container to `<home>/state/ward/mem-ledger.jsonl`:

- **House programs** are found by their **command line**, never by their cgroup. A house process started from a
  terminal pane or another tool's session lands in that tool's cgroup, and no unit owns it. The list of what counts
  as the house is `config/house-programs.txt`. A seat adds its own lines in `<home>/config/house-programs.txt`, and
  those are read first. Each line gives resident memory, swap, CPU seconds and the number of processes.
- **Units** (every `*.service` cgroup) and **containers** (docker, podman, CRI scopes): `memory.current`, anonymous
  memory, swap, `memory.peak` and CPU seconds.

The ledger is a data log. Lines are only appended. On the first sample of a new ISO week, the last week's file is
compressed beside it (`mem-ledger-<year>-W<week>.jsonl.gz`).

## The four signals

| Signal | Red when | Line (in `<home>/config/box-watch.env`) |
|---|---|---|
| `leak` | memory plus swap rose over the window, was up at every check, and never fell back. A restart inside the window starts the count again, and so does a process joining or leaving: a program that gains one instance per session never reads as a leak. | `BOX_LEAK_MB=50`, `BOX_LEAK_HOURS=6`, `BOX_LEAK_CHECKS=3` |
| `budget` | over its declared budget (`budget:` in `config/units.yaml` or an app's `app.yaml`) for a quarter of an hour | `BOX_BUDGET_MINUTES=15` |
| `idle-burn` | it averaged this share of a core over the hour. The watch cannot see requests, so the notice says *if nobody used it*. | `BOX_IDLE_CPU_PCT=2`, `BOX_IDLE_HOURS=1`, `BOX_IDLE_EXEMPT=` |
| `swap-held` | more in swap than in memory, and over the line, for an hour | `BOX_SWAP_HELD_MB=200`, `BOX_SWAP_HELD_MINUTES=60` |

For a unit, the signals read **anonymous memory plus swap**. `memory.current` also counts the page cache, which the
kernel takes back on its own and which is not a leak. Agent sessions are in the ledger, but only `swap-held` is judged
for them. Their size is a matter for the machine's lanes, not a leak in our code.

A program inside a unit that is red for the same signal is the same finding, so it is said once, by the unit.

**Your switch is the truth (plan 404).** A name in `BOX_OFF`, or a service you switched off at the desk (with its
units and containers), is shown as `off` and never rings. The security audit reads the same switch: a public address
you switched off is no longer called "not answering". A unit that is switched off but still running is
its own finding, said once: something keeps starting it.

Each signal rings **once**, through the same road as the rest of the box watch (`bin/notify/send.sh`, HIGH). It rings
again only after it clears and turns red again. Every notice names the program, the numbers, the trend and the next
command to run.

## Budgets

A unit in `config/units.yaml`, or an app in its `app.yaml`, may declare what it may hold and burn at rest:

```yaml
budget: { memory_mb: 150, idle_cpu_pct: 2 }
```

An app's budget covers every unit it lists. A unit or app with no line is reported as **no budget**, never guessed. A
malformed line is reported as **invalid** and never applied. `box-watch.py budgets` lists them all.

`units.sh ceilings` shows, as a **dry run**, the `MemoryHigh` (twice the budget, where the kernel starts reclaiming)
and `MemoryMax` (three times, the hard stop) each unit would carry. Nothing writes them until you answer plan 409
question 2: may systemd stop a house service at three times its budget?

## Use it

```
python3 bin/ward/box-watch.py ledger                          # who holds what, the trend, and what is red or off
python3 bin/ward/box-watch.py ledger bin/bridge/mimir-bridge.py   # one program
python3 bin/ward/box-watch.py read                            # every signal now, the ledger's included
python3 bin/ward/box-watch.py budgets                         # every unit and app: its budget, or "no budget"
bin/engine/units.sh ceilings                                  # the ceilings a budget would set (dry run)
```

The signals read a short history kept in `<home>/state/ward/mem-ledger-state.json`. They never re-read the ledger, so
the watch does not slow down as the ledger grows. One sample costs about 0.15 s of CPU.

## Beside the soak ledger (plan 286)

The house has an older leak ledger: `bin/ward/soak-sampler.sh` (plan 286 P0) writes `<home>/state/soak/services/` and
feeds Hlidskjalf's Health view. It measures what this one does not (file descriptors, inotify watches, GPU memory,
restarts), but it finds services by unit only, and its timer (`ymir-soak.timer`) is not seated on any seat measured
on 2026-12-11. This ledger is the one that runs: it sits inside a watch already seated everywhere. Plan 409 §4.5 asks
for one collector, so which of the two the Health view reads is a decision for the Allfather. Nothing of the soak ledger
was changed or removed.

## Proof

`bin/ward/tests/test_box_ledger.sh` uses a fake `/proc`, a fake cgroup tree, a fake clock and a fake `units.yaml`. It
checks: a program is found by its command line in a terminal's cgroup; each signal turns red; a restart, a fall back or
an agent is no leak; a budget's own idle line; an exempt unit; the operator's switch; once-only notices; the weekly
rotation; and the `ledger` view. Gate `box-ledger`.

## The week in prose

`bin/ward/box-watch.py letter` prints what this seat's ledger saw in the last seven days: the most memory, the most CPU,
what grew, and what is over its budget. It sends nothing. Sending it on a schedule waits for the operator's answer
(plan 409, question 5).

## CHANGE LOG

- 2026-12-11 — the memory ledger and its four signals (plan 409 §4.1–4.2, step 1).
- 2026-12-11 — rework of pull request 1058: the leak's history restarts when a program's instance count changes too, and
  agent sessions are named as a kind, not by a harness (RULES/53).
- 2026-12-11 — budgets: the `budget:` line, the `budgets` view and the dry-run ceilings (plan 409 §4.3–4.4).
- 2026-12-14 — the `letter` view: the week in prose (plan 409 §4.5).
