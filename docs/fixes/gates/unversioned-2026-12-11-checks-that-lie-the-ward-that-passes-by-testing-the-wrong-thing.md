# Checks that lie: the ward that passes by testing the wrong thing

**Date:** 2026-12-11 · **Component:** gates · **Found by:** the masterplan of 2026-12-11, ruling 1 (fix-first list)

## What broke

Three checks reported the wrong thing.

1. **`nda-guard` judged the wrong tree and called it clean.** It resolved a relative file name against the tree the
   script lives in, not the tree the caller stands in. Run from another checkout, `nda-guard.sh check a.txt` found no
   `a.txt` there, skipped it without a word, and exited 0 on a file that held a protected company name. Its git
   modes always read the script's own repository, and a failing `git` returned an empty diff, which also read as clean.
2. **`ymir_errand close` never closed an errand.** The MCP door (`bin/mcp/ymir-mcp.py`) ran
   `seats.sh close <errand-id> <terminal> <note>`. `seats.sh close` takes a pane id, so every close answered
   "no such pane" and left no record. The pi and OpenCode doors close through `eindri-acclaim.sh` and then
   `eindri-control.sh exit`; the MCP door was the odd one out.
3. **Four delivery tests were red, each for a stale fixture or a test bug, not a product fault.**
   - `test_acclaim_well` ended `done` with no `--evidence`. The Veil (plan 350 B1) correctly ends that `unproven`.
   - `test_ping_room` never named the room's public host, which `claim` now requires (RULES/42), and its file check
     put `$YMIR_HOME` inside single quotes in a `bash -c` string, so the path never expanded.
   - `test_snotra_autojoin` never named the operator's own meeting host, which now lives in the home's config, so
     the Ping platform was not recognised.
   - `test_relaunch_one_seat` allowed only Opus, but a Claude errand with no `--model` resolves to Sonnet by weight.
   - `test_reap` (found by the full suite run, not on the reported list): `reap.sh` fetches, and git 2.48+ re-creates a
     deleted `origin/HEAD` on every fetch, so the door never refused a repository whose default was unrecorded. That one
     is a product fault, not a stale fixture.

## The fix

1. `nda-guard.py` resolves a named file as given, then under the caller's repository, then under its own tree. A file
   found nowhere is a **refusal** ("file not found, so not judged"), never a skip. The git modes read the repository the
   caller stands in, and a `git` that fails says `NOTHING was judged. This is not a pass.` and exits 1. An empty tree
   listing is refused the same way. `nda-guard.sh` no longer changes into its own tree before it runs.
2. `ymir_errand close` claims the outcome through `eindri-acclaim.sh` (one durable report, the wake, the ledger), then
   stops the seat with `eindri-control.sh exit`. A new optional `evidence` argument carries one proving command per
   line; a `done` with none ends `unproven`, as the Veil intends.
3. `reap.sh` fetches with `remote.origin.followRemoteHEAD=never`, so the base stays the one the repository recorded.
4. The tests now state what they depend on: `--evidence true`, `PING_ROOM_HOST`, `AUTOJOIN_PLATFORM_HOSTS` (invented
   `example.org` names), and Sonnet on the Claude allow-list. No ward or product behaviour was loosened.

## The test

- `bin/gates/tests/test_nda_guard.sh`: 3 new cases (a relative file judged where the caller stands, a missing file
  refused, a git failure says nothing was judged); 40 pass, 0 fail. The first fails before the fix.
- `bin/mcp/tests/test_errand_close.py`: close goes through acclaim then control and never reaches `seats.sh`.
- Before the fix on a clean tree: `test_ping_room` 14/2, `test_snotra_autojoin` 17/1, `test_relaunch_one_seat` 2/3,
  `test_acclaim_well` 2/2 (passed/failed), `test_reap` 2 failed. After: all four green.

## Design questions left open

- A `done` with no `--evidence` is `unproven` (exit 5), so `ymir_errand close` with the default terminal still exits
  non-zero unless the caller passes evidence. That is the Veil working as designed, not a bug; whether a bare close
  should be allowed is the Allfather's rule to set.

## CHANGE LOG

- 2026-12-11 — written with the fix; `test_reap` and `reap.sh` added after the full suite run (errand sindri-checks-that-lie-the-ward-39282412).
