## agents · 2026-12-15 — a test cannot seat a real worker: `YMIR_TEST_ROOT` fences `eindri-start` (P-0114)

### Why
A test ran the real `bin/agents/eindri-start.sh` against a fixture; when the governor failed to
refuse it seated three real workers on a limited machine (P-0114).

### Files
- `bin/agents/eindri-start.sh`
- `bin/agents/tests/test_start_test_root.sh`
- `bin/fleet/tests/test_room_governor.sh`
- `bin/agents/tests/test_sender_direct.sh`, `test_dispatch_outside_pane.sh`, `test_start_over_ssh.sh`
- `bin/seat/tests/test_seat_launch_and_names.sh`
- `bin/gates/checks.d/9376-start-test-root.sh`

### What
When `YMIR_TEST_ROOT` is set, `eindri-start.sh` refuses (exit 3, before any backend, claim or
brief) an ordinary seat whose target folder lies outside that fixture. `--dry-run` is not
refused. The governor test and the other fixture-based tests that call the real door now set
`YMIR_TEST_ROOT` to their own temp root.

### Verified
```bash
bash bin/agents/tests/test_start_test_root.sh    # outside refused; inside reaches the road; dry-run passes
bash bin/fleet/tests/test_room_governor.sh       # 56 passed, 0 failed
```

## CHANGE LOG

- **2026-12-15** — sindri (errand fix-plan-445): the `YMIR_TEST_ROOT` guard and its test, gate 9355. Source: plan 445 item 3; P-0114.
