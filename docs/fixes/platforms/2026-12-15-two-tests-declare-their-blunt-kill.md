# platforms · 2026-12-15 — two tests declare their blunt kill

The NSR platform gate (`check_platform.sh`) failed on the heart at 02:30, so
`nornir-job-nsr-compliance.sh` failed nightly. It flagged `kill -9` in two test scripts that
did not carry the gate's own declaration (`# kill: <why>`).

### What changed

| file | change |
|---|---|
| `bin/forge/tests/test_local_ci.sh` | The two `kill -9` cleanup lines carry `# kill: a hung guard process` and `# kill: a hung configured command`. |
| `bin/seat/tests/test_worker_scope_reap.sh` | The cleanup lines carry `# kill: ...` stating why each process is ended abruptly. |

### Proof

```
bash .compliance/gates/check_platform.sh
```

`[check_platform] PASS`.
