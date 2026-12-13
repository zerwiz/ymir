# A GitHub address that does not answer skips the pass, not fails the unit

**Date:** 2026-12-13 · **Component:** forge · **Found by:** the overnight failed-unit list on two machines on one LAN.

## What broke

From one LAN, one of the two addresses DNS gives for GitHub's API stopped answering (no ping, curl timed out), and the
other kept answering. Another site reached both. So about half of all GitHub calls timed out. Every door that met one
timeout ended `failed` at once:

- `home-sync-clock`: "fetch failed", exit 1.
- `pr-watch` and `review-seat`: "REFUSED — no GitHub identity answers (gh api user)", exit 3.
- `heimdall-ssh-keys`: "curl: (28) Connection timed out", exit 1.

The network is mended at the router or the ISP, not here. The doors should not break on it.

## The fix

- **One helper, `bin/forge/github-reach-lib.sh`.** `github_call <cmd…>` runs a GitHub call. A network failure
  (a timeout, a refused connection, a failed lookup) is tried again, 4 tries in all, with waits of 2, 5 and 10
  seconds. Each try is a new process, so a new lookup, which often lands on the address that answers. An auth or
  permission refusal (401, 403, 404, "not logged in", "permission denied") is never tried again and keeps its own
  exit code. When every try fails on the network, the call returns 75 (`EX_TEMPFAIL`). The house had no shared
  retry helper for GitHub before this one.
- **The doors exit 75 with one line**, such as `pr-watch: GitHub did not answer on <machine> — skipped this pass`.
  - `warden-lib.sh`: `warden_gh_login` calls through the helper. `warden_require_identity` returns 75 when GitHub
    never answered, and the new `warden_refused <rc>` ends the door with 75 (or 3 for any real refusal). The five
    warden doors (`pr-watch`, `review-seat`, `issue-watch`, `ship-watch`, `review-watch`) use it. `pr-watch`'s
    `gh pr list` goes through the helper too.
  - `home-sync-clock.sh`: the fetch and the push go through the helper. 75 means skipped; every other failure is
    the same as before.
  - `heimdall-ssh-keys.sh`: the key fetch goes through the helper. If no user's keys could be fetched only because
    GitHub was silent, it exits 75 and leaves the keys on disk as they were. A 404 or a bad key is still 1.
- **The units count 75 as success.** The five warden doors carry `SuccessExitStatus=75` beside the existing 78
  (`.agents/config/units.yaml` `extra:`). `home-sync-clock` and `heimdall-ssh-keys` write their own units
  (`--install-timer`, `timer install`), so those writers now add `SuccessExitStatus=75`.
- **A long outage is still seen.** Every call stamps `<state>/github-reach.json`. A success clears the streak. A call
  that never got an answer keeps when the streak began. The trouble panel has a new `github` row: RED once no call
  from the machine has had an answer for an hour (`TROUBLE_GITHUB_S`, default 3600 seconds), SKIP when nothing has
  stamped yet. Nothing watched GitHub's reach before this.

## Test

`bin/forge/tests/test_github_reach.sh` uses stand-ins for `gh`, `git`, `curl` and `systemctl`, with a fenced home,
state and unit directory. It covers the helper, the warden gate, the home's clock, the SSH-keys ward, the rendered and
written units, and the trouble row. 38 of 38 pass. Against `main`, all 38 fail.

## Not done here

Units already installed keep their old text until their writer runs again (`units.sh write`, `home-sync-clock.sh
--install-timer`, `heimdall-ssh-keys.sh timer install`). This change restarts nothing and moves no pin.
