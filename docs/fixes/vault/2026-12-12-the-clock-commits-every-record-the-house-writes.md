## vault · 2026-12-12 — the home's clock commits every record the house writes, not only the runes

### Why

`home-sync-clock.service` on the heart failed every hour (exit 3): `held,16 dirty file(s) and 1 local commit(s) — the
clock never commits a scratch file`. Read on the heart, every one of the dirty tracked files was a record the house
writes on its own clock. None of them was scratch.

| Files | Written by |
|---|---|
| `hodd/machines/<host>/{running,agents,cron,tunnels}.yaml`, `running.md` | `bin/records/running-inventory.sh`, `registries-refresh.sh` |
| `hodd/identity/names.yaml`, `services.yaml` (its tunnels block) | `bin/agents/name-registry.sh`, the tunnel refresh |
| `hodd/memory/mail/messages.jsonl`, `notified.jsonl` | the mail spine's import, redacted by the home's clean filter |
| `hodd/data/<errand>/brief.md`, `prompt.md` | the review seat and the dispatch, per errand |
| `hodd/memory/comms/telegram.jsonl` | already a record, but held back by the others |

These were committed by hand whenever someone noticed (`home (<the heart>): sync the uncommitted record by name`). Until
then, the heart's home did not push. Its stale copy of the plans also fed the update loop's red proof.

### What changed

`bin/vault/home-sync-clock.sh` widens its record list to these kinds. It also commits a NEW record of the same kinds,
such as a new errand's brief. The mail logs are committed only while the redaction filter is seated. Anything else dirty
still holds the clock, as before, and the hold line now names the first three files that hold it.

### Proof

`bin/gates/tests/test_home_sync_clock.sh`: 10 passed. The five new rows fail on the old clock. A stray `config/*.env`
beside the records is never swept up.

### Left for the operator's home

On the heart, `config/box-watch.env` and `config/gimle.env` are untracked and not ignored. The home's `.env*` pattern
does not match `gimle.env`. They do not hold the clock, which never adds `??` files outside the record kinds, but the
home's `.gitignore` should name `config/*.env`.
