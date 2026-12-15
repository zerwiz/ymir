## forge · unversioned · 2026-12-15 — the temp directory has a size cap as well as an age one

### Why
`tmp_sweep.py` removed Claude task outputs and finished errand scratch older than two days, and nothing else. A
worker's measurement copies of `state/` (17 GB) were younger than that, and a machine's 63 GB RAM-backed `/tmp` hit
ENOSPC and stopped another errand (P-0091). A cap by age alone cannot stop a young, large file.

### What changed
- `bin/forge/tmp_sweep.py`: `--max-gb` (default `YMIR_TMP_MAX_GB`, else 0 = off). When the house's temp
  SCRATCH is over it, the SAME candidates (Claude task outputs, the known scratch globs) are removed oldest first
  until the scratch is under — still never a path a live process holds, a running errand's scratch, another
  user's file or another filesystem. The cap measures the scratch, not the whole filesystem: on a dev box /tmp is
  the root disk, and a filesystem-wide cap would reap every folder on every run. The output gains
  `scratch_mb_before, scratch_mb_after, cap_mb, size_removed` after the existing columns (the schedule row's
  `-f5` is unchanged), and exit 3 now means "still at or over the inode threshold OR the size cap".
- `bin/forge/housekeeping.sh tmp`: resolves the cap from `config/builds.yaml` (`tmp_max_gb`) through
  `bin/engine/build-cache.sh tmp-max-gb`, so the size budget has one home with the build's.
- `bin/time/nornir-job-tmp-sweep.sh`: the wake names the size as well as the inode share.

### Files
- `bin/forge/tmp_sweep.py`
- `bin/forge/housekeeping.sh`
- `bin/time/nornir-job-tmp-sweep.sh`
- `bin/forge/tests/test_tmp_sweep.sh`

### Proving it
`bash bin/agents/build-nice.sh -- bash bin/forge/tests/test_tmp_sweep.sh` — a fresh scratch folder is kept by age and
removed by size, a folder that is not known scratch still stays, and a filesystem over the cap exits 3.

## CHANGE LOG

- 2026-12-15 — Sindri (errand fix-plan-436), plan 436. Source: P-0091 and the plan's third fix.
