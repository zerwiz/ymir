## forge · unversioned · 2026-12-04 — the temp directory is swept before it runs out of inodes

The tmpfs held 986,022 of its 1,048,576 inodes and gcc aborted in `make_temp_file`. The bulk was the Claude Code task
outputs under `<tmp>/claude-<uid>`, which nothing cleaned, and errand scratch folders.

### What changed

- `bin/forge/tmp_sweep.py` (new) and `bin/forge/housekeeping.sh tmp [--yes]` — removes files older than two days under
  `<tmp>/claude-<uid>` and the folders that leave empty, and whole finished errand scratch folders (`fm-<id>`,
  `ymir-prove-*`, `ymir-scrub-*`, `ymir-storm.*`, `ymir-soak.*`, `errand-procs.*`, `ymir-*-test*`). It never removes a path a
  live process holds (`/proc/*/cwd`, `root`, `fd`), a running errand's folder, a link target, another filesystem or
  another user's file. Without `--yes` it only reports.
- `bin/time/nornir-job-tmp-sweep.sh` and an hourly row in `config/cron.yaml.example` — runs the sweep and, when inode
  use is still at or over 80 percent, wakes the helm once an hour. This is a row on the existing schedule, not a daemon.

### Proof

`bash bin/forge/tests/test_tmp_sweep.sh` builds a fake tmp root and a fake `/proc`: old outputs go, fresh ones stay, a held
file and a folder that is a process's working directory stay, a running errand's folder stays, an unknown folder is never
touched, and a 91 percent reading queues one wake.
