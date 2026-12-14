# Gates: the arm and the workers stop loudly, and a seat test no longer re-points the live seat files

**Plan 389, done means 2.** Built 2026-12-14.

## Why

Plan 389 asks that the scripts run by services, the arm and workers cannot stop without saying so. The hardened
folders held only the Snotra services and the seat clocks. Eleven `set -e` scripts under `bin/agents/` and
`bin/time/` had no ERR trap.

A second fault was found while proving it: `bin/gates/tests/test_hermes_seat.sh` rendered the seat surface into the
real home. Run from a worktree, it re-pointed the live seat files of the machine at that worktree.

## What changed

- The eleven scripts source `bin/gates/loud-stop.sh` right after `set -e`. Control flow is unchanged.
- `config/hardened-folders` now lists `bin/agents/`, `bin/seat/`, `bin/voice/`, `bin/forge/`, `bin/time/` and
  `bin/fleet/`, so a new script there cannot ship without a trap.
- `test_hermes_seat.sh` renders into a throwaway home and checks that the live seat files are left as they were.

## Proof

- `bin/gates/tests/test_script_audit.sh`: red before (six folders not hardened), green after. A planted failure now
  reaches a stand-in notify door with the script's name, line and command.
- `bin/gates/guards/script-hardening-guard.sh --scan`: clean, 503 scripts.
- `test_hermes_seat.sh`: the two seat-file checks pass. Its two `hermes` MCP checks fail on this machine before and
  after this change.
