# Vexa reads its keys through the door's --out road

**What was wrong.** The secrets door stopped printing values (P-0105): `hodd.sh get` without `--out` refuses
with exit 2 and an empty stdout. Five Vexa callers still read that stdout, so every key they asked for
came back empty in real use: `go-proxy.py`, `meetings.sh`, `vexa-local.sh` (twice) and `vexa-services.sh`.
`bin/vault/tests/test_no_door_prints_a_value.sh` failed 50/1 on them.

**The repair.** The shell callers take the key with `hodd_read` from `bin/vault/hodd-lib.sh`, which goes by a
0600 file removed at once. `go-proxy.py` asks the door with `--out` into a private temp file and deletes it.
The presence check in `vexa-services.sh` uses `hodd.sh names` and never fetches a value. The door stubs in
`test_vexa_services.py` and `test_vexa_services_install.sh` follow the new contract.

**Test.** `bin/vault/tests/test_no_door_prints_a_value.sh` (51 passed, 0 failed), plus the Vexa tests in
`systems/snotra/tests/`.

## CHANGE LOG

- **2026-12-15** — Eindri (rework-1290): written with the change, on the judge's item 1 for pull request 1290.
