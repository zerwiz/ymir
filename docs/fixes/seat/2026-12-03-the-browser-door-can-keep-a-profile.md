# Seat: the Playwright browser door can keep a profile of its own

**Plan 398 (F4). Built and tested 2026-12-03.**

## Why

`bin/seat/playwright-mcp-launch.sh` always ran `--isolated`, with an in-memory profile. Every visit to a signed-in site
therefore landed on a login page, every session.

## What changed

- `YMIR_PLAYWRIGHT_PROFILE=<absolute dir>` replaces `--isolated` with `--user-data-dir <dir>`. The directory is made
  mode 700. It is off by default, so nothing changes unless the operator names a directory.
- The door refuses a relative path, and a path under `~/.config`, `~/.mozilla` or `~/snap`. The agent gets a profile
  of its own and never the operator's browser profile.
- `YMIR_PLAYWRIGHT_HEADED=1` drops `--headless`, for the one sign-in a person does by hand.
- `--print-args` prints the browser flags the door would pass, and exits.

## Proven

`bin/seat/tests/test_browser_door.sh`: 14 of 14 pass. Five checks are new: the default stays headless and isolated,
a named profile is kept and private, headed mode, and both refusals.
