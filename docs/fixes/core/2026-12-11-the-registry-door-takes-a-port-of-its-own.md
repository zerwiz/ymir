## core · unversioned · 2026-12-11 — the registry door takes a port of its own

### Why

The judge on pull request 1051 (plan 312) found the registry's port 8323 unwarded by RULES/07: it is a four-digit
default, and 8323 is already the documented default of the calendar mesh door (`tools/calendar/reader.mjs`,
`DEFAULT_PORT`). Two services on one machine would have claimed the same number.

### What changed

- `ymir/resolve.py`: `PORTS['registry']` moves from 8323 to **11752** (`YMIR_REGISTRY_PORT`).
- `bin/ward/door_ward.py`: `door_ports()` reads the same default, so the heart publishes the registry's ward.
- `bin/ward/security-audit.sh`: the record-door list now judges the registry door with the others, so a registry bound
  on the tailnet is rated like every other record door.
- `bin/fleet/tests/test_fleet_ensure_record_doors.sh`: the doors loop covers the registry's port, beside main's home
  door (8324).
- `docs/features/the-registry-answers-where-who-up.md` and `docs/fixes/core/unversioned-2026-12-11-the-registry-answers-where-who-up.md`:
  the page and the original note name 11752 and say why.

### The number

11752 is five digits (RULES/07-C), inside `10000–12767` because a warded door is published at port + 20000
(`YMIR_DOOR_WARD_OFFSET`) and that ward has to stay under the kernel's ephemeral range (`32768`). It was free when
chosen: `ss -ltnH` held no listener on 11752 or 31752, and `git grep -n 11752` found nothing in the tree. Each code
line carries `allow-port: <why>` with the reason, as main's home door does, and the fix note names the calendar's 8323
so the collision cannot be re-made by accident.

### Proof

`bash bin/gates/guards/lessons-guard.sh --base origin/main` — clean, 15 changed files judged.
`bash bin/fleet/tests/test_fleet_ensure_record_doors.sh` — PASS. `python3 bin/ward/tests/test_door_ward.py` — 16 tests,
OK. `uv run --frozen pytest -q` — 132 passed. `bash bin/gates/guards.sh --base origin/main` — every local ward PASS; the
two INHERITED rows name files this change does not touch.

### Also in this push

Rebased onto `origin/main` at `a5a82b7be`: main's home door (`YMIR_HOME_DOOR_PORT`, 8324) stays in `PORTS` and in
`door_ward.door_ports()`, main's `cli.py` verbs stay beside `registry`, and the doors test loop covers both doors. The
tree of that rebase is identical to the head already pushed (`5da5d9c69`), so this push is a fast-forward and nothing
was rewritten.
