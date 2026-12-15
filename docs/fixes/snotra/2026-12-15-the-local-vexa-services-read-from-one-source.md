# The local Vexa services read ports and keys from one source, and ask before going online

## What was wrong

- The model door used a four-digit port written in three files, and its unit did not set it.
- Vexa's own ports were written into the scripts instead of read from its `.env`.
- The door took the Go key and address from a second place, not the vault and the house's setting.
- The install sent a Vexa on a local model (confidential meetings) to the online plan without asking.
- The calendar mirror guessed the home and the code tree.
- The install and the tailnet door had no test.

## What changed

- The door's port is a five-digit default in the installer. Vexa's ports come from its `.env`.
- The Go key comes from the vault door. The address is `OPENCODE_GO_ANTHROPIC_URL`, shared in `vexa-lib.sh`.
- A Vexa on a local model is refused without `--online`, and nothing is written.
- The home and the calendar door are resolved at install and written into the units. Missing is refused.

## Proof

`bash systems/snotra/tests/test_vexa_services_install.sh`
`python3 systems/snotra/tests/test_vexa_services.py`

The door's Caddy settings are checked as written. No running Caddy was tested.

## CHANGE LOG

- 2026-12-15 — written by errand rework-1281-5a8f090, from the review of PR 1281.
