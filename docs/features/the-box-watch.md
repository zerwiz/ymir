# The box watch — the machine says it is drowning before the shell stops opening

**What it is.** `bin/ward/box-watch.py` reads the machine itself once a minute: how many processes it
starts, its load, its swap, any process that burns a core for minutes, any process left running after its
terminal closed, and its free disk. When one crosses its line, you get one notice that names the culprit (pid,
command, how long, how much) and the exact command that would stop it. It never stops anything itself.

**Why it exists.** On 2026-12-03 a dev box ran about 1,400 new processes a second for hours: two app launch
loops, two helper shells waiting on themselves, and the arm's own handoff sweep. Load was 16 to 20 and 72 GB of
swap was in use. Nothing said a word until new shells would not open. Every number was on the box.

**What you need.** Linux with `/proc` and cgroup v2 (systemd). Elsewhere there is nothing to read, and the
watch stays quiet. The trouble panel (`docs/features/the-trouble-panel.md`) reads the house; this reads the
machine.

## The signals

| Signal | Red when | Line (in `<home>/config/box-watch.env`) |
|---|---|---|
| `forks` | new processes or threads a second, over a 1 s sample. The notice names the leaf cgroup with the most CPU, the command it keeps starting, and its parent | `BOX_FORKS_PER_SEC=300` |
| `load` | the 1-minute load against the CPU count | `BOX_LOAD_PER_CPU=0.75` |
| `swap` | swap in use | `BOX_SWAP_GIB=16` |
| `hot` | one process at or above a share of one core, for minutes | `BOX_HOT_PCT=80`, `BOX_HOT_MINUTES=10` |
| `orphan` | a process that holds a terminal whose session has ended (the window closed, the work went on), still burning CPU | `BOX_ORPHAN_PCT=5` |
| `disk` | free space under each path | `BOX_DISK_FREE_GIB=50`, `BOX_DISK_PATHS=/` |

The template is `config/box-watch.env.example`. The defaults are counsel until you set your own.

## The memory ledger (plan 409)

Every five minutes the watch also writes down who holds the memory: every house program (found by its command line,
so it is counted whatever cgroup started it), every unit and every container. It judges four more signals from that
history. The whole of it is in [the lean house](the-lean-house.md).

## How you see it

A signal that turns red goes once through the hotline, `bin/notify/send.sh --source ward --severity HIGH`:
the arm that owns this machine gets it as a turn, the desktop speaks it, and Telegram carries it when no agent
answers in time. A signal that stays red is not repeated. One that clears and turns red again is news again.
An example line:

> box-watch <host>: 870 new processes or threads a second (line 300) — the most CPU is in
> ymir-syn-watch.service (116% of a core), which keeps starting: bash …/eindri-handoff.sh sweep (x3484 seen);
> stop it: systemctl --user stop ymir-syn-watch.service

The stop line never names a desktop or session unit (Hyprland, the user manager, D-Bus, PipeWire). It names a
unit only when the culprit is nearly all that unit holds. Otherwise it names `kill <pid>`.

## Use it

```
python3 bin/ward/box-watch.py read            # the reading now, nothing kept or sent
python3 bin/ward/box-watch.py check --dry-run # what it would send
python3 bin/ward/box-watch.py ledger          # the memory ledger: who holds what, the trend, what is red or off
bin/engine/units.sh write box-watch           # install the every-minute timer from the pin
```

## Proof

`bin/ward/tests/test_box_watch.sh` (a fake `/proc` and cgroup tree, a fake clock): each signal, the culprit, its
stop line, the desktop-unit rule, once-only notices, and that nothing in the watch kills. Gate `box-watch`.

## CHANGE LOG

- 2026-12-03 — the box watch is born (errand from the slow-box night).
- 2026-12-11 — the memory ledger and its four signals join the watch (plan 409 §4.1–4.2); the example notice names the
  host by its shape, never a machine's name (RULES/04).
