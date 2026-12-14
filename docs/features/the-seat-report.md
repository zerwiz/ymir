# The seat report — one question, one answer

**What it is.** One command tells what this machine's Ymir is doing: how old the running copy is, whether scheduled
jobs are readable, what is waiting to be read, which workers are running and which work was never pushed.

```bash
bin/fleet/seat-report.sh --json
```

It changes nothing. It never prints an address, and a thing it cannot measure says `unknown`.

## CHANGE LOG

- 2026-12-14 — written with the door (plan 334, phase A).
