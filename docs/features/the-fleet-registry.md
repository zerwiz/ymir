# The fleet registry: derived from each machine, never typed

## What it is

Each machine measures itself: its graphics card, the models its local server offers, the agent tools installed and
the free disk. That is its capability record. The fleet registry in your home (which machine has which role, whether
it is up, what it serves) is written from those records, so it says what the machines are, not what someone typed
months ago.

## What you need

- The registry files in your home: `hodd/data/fleet.json` and `hodd/data/fleet-models.json`.
- SSH from the machine you run this on to the others, without a password prompt.
- If a model server asks for a key: `LLAMA_SWAP_API_KEY` in your vault.

## The commands

```sh
bin/fleet/machine-record.sh write            # measure this machine
bin/fleet/machine-record.sh show             # every record this machine holds
ymir fleet collect                           # ask every machine for its record and keep them here
bin/fleet/registry-check.sh derive           # ask every machine, print what would change
bin/fleet/registry-check.sh derive --write   # write it; you then commit your home
```

Each machine writes only its own record, so the others are asked for theirs. Both happen each time
`bin/fleet/fleet-ensure.sh ensure` runs, and every 15 minutes if your `config/cron.yaml` has this row (`ensure`
tells you when it is missing):

```
@every:15 bin/time/nornir-job-fleet-jobs.sh
```

## What is decided for you

| Field | How it is set |
|---|---|
| `state` | `up` when the machine answers, `dark` when its tailnet name does not |
| `gpu` | from `nvidia-smi` |
| `models` | from the local server's `/v1/models` |
| `forge` role | a card of 8 GiB or more (`YMIR_FORGE_MIN_VRAM_MIB`) that serves models |
| `dev` role | added when the machine has a Ymir tree and pi, and is not the heart, a phone or rented |

Other roles are yours to set. They are never changed.

## Limits

- Anything that cannot be read is left as it was and named on screen.
- A machine that refuses your SSH key is reported, not marked dark.
- A machine reached only by a bare address is never marked dark; give the row `ssh_port` if its port is not 22.
- The command does not commit your home.

## If it does not work

- `ssh refused this machine's key`: add this machine's key to that one, then run it again.
- `rail unread`: the model server did not answer, or the key is wrong.
- `show` lists only this machine: run `ymir fleet collect`.
- `show` lists nothing: no record has been written here. Run `write`, or `ymir fleet collect`.

## CHANGE LOG

- **2026-12-10** — opened with the `derive` verb (errand registry-and-law-true).
- **2026-12-12** — each machine now collects the others' records (`ymir fleet collect`; queue row 1.15).
