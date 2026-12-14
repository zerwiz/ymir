# Heart backup — nightly snapshots, proven by a restore

## What it is

`bin/time/heart-backup.py` runs on a machine that is always there. It pulls the folders of another machine over
ssh into one dated folder per night. Unchanged files are hard links, so a night costs only what changed.

It is **off** until the home's `config/heart-backup.yaml` says `enabled: true`.

## Commands

| Command | What it does |
|---|---|
| `bin/time/heart-backup.py run` | take tonight's snapshot, then prune |
| `bin/time/heart-backup.py status` | name the newest snapshot; exit 1 when a night was missed |
| `bin/time/heart-backup.py restore-test` | restore the newest into a scratch folder and check every database |
| `bin/time/heart-backup.py prune` | keep the daily nights, then one a week |

## Settings

```yaml
enabled: true
source: <ssh name of the machine to copy>
root: "~"
dest: ~/backups/heart
keep_daily: 14
keep_weekly: 8
paths: [Documents/ymirhome, work]
sqlite: [.someapp/*.db]
```

Use storage that is always there, never a removable drive. Secrets travel only to your own machines, and the
destination is readable by its owner alone.

## Not covered

Docker volumes need root and are not copied.

## CHANGE LOG

- 2026-12-14 — Eindri plans-410-425: written with the tool (plan 413).
