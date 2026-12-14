# The house watches its disk and containers

**What it is.** The house measures the free disk and its containers, and says when something is wrong before a
crash does.

| What you see | What it means |
|---|---|
| The disk is filling | less than 100 GiB free (a warning), or less than 50 GiB (act now) |
| btrfs has nothing left to allocate | writes are about to fail, even if free space looks fine |
| A container is unhealthy, or cannot find its siblings | it is restarted once; if that does not help, you are told |
| A container raised from a worktree or scratch folder | someone started it and probably forgot it |
| Two containers of one service, or a pile of stopped ones | something to clean up |

## What it does by itself

- The guardian measures every five minutes and reports each finding once.
- Every 15 minutes, a broken container that has an owner is restarted, at most once an hour. Nothing is restarted
  during a call.
- Each night, finished containers that are **marked** reapable (`ymir.reap=true`, or a meeting bot) and older than
  a day are removed. Images and volumes are never removed.

## Look yourself

```bash
bin/ward/house_probe.py
```

```bash
bin/ward/house-mend.py reap --dry-run
```

## Change the lines

Set them under `house:` in your home's `config/guardian.yaml`. The defaults are listed in
`.agents/config/guardian.yaml.example`.

## What you need

Docker for the container checks. Without it, only the disk is measured.

## CHANGE LOG

- 2026-12-14 — written with the probe (plan 337).
