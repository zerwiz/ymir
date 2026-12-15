# A capped model lane holds the errand

## What it is

When an online model lane is at its limit (the Claude weekly limit, the OpenCode Go
weekly limit) or absent, Ymir no longer seats a worker just to watch it die. It **holds
the errand** that was waiting for that lane, records the lane's reset time, tells the
helm once, and starts the errand again when the lane opens.

The lane's state lives in the one catalogue door, `bin/model/catalog.sh`:

- `up` — the lane can take a run
- `capped` — with the reset time, written from the first refusal
- `absent` — the harness or provider is not on this machine
- `signed-in-as` — the account a Claude seat is signed into

## What you need

- Ymir installed and raised.
- The Nornir row `@every:5 bin/time/nornir-job-held-lanes.sh` (shipped in
  `config/cron.yaml.example`; copy it into your home's `config/cron.yaml` if your home
  predates the row).

## Do it

```bash
bin/model/catalog.sh --lanes                     # every lane's state
bin/model/catalog.sh --lane-state claude         # one lane
bin/model/catalog.sh --lane-set opencode-go up   # mark a lane open by hand
bin/agents/lane-hold.sh list                     # held errands
bin/agents/lane-hold.sh release                  # start any held errand whose lane is open
```

A model name the catalogue does not list is refused at the door of the caller, and the
refusal names the nearest listed model:

```bash
bin/model/catalog.sh --require opencode-go/deepseek-v4-pro --harness pi
bin/model/catalog.sh --has nonesuch/model
```

`test_catalog_names.sh` scans the live configs and fails on a model this seat does not
serve.

## Notes & limits

- A held errand is written to `<home>/state/held/<id>` with the exact argv it was held
  with, so the Nornir row can start it again.
- The helm is told once per held errand through the durable wake queue.
- No fallback model is chosen silently: the errand waits for the lane it was sent to.
- A dry run (`--dry-run`) never creates a hold record.

## If it does not work

- **The errand says `held` but nothing starts**: run `bin/model/catalog.sh --lanes` and
  `bin/agents/lane-hold.sh list`; once the lane reads `up`, run
  `bin/agents/lane-hold.sh release`.
- **A model is refused with `nearest listed model`**: pass the named model, or add it to
  the seat's config; the catalogue is `bin/model/catalog.sh`.

## CHANGE LOG

- **2026-12-15** — created for plan 437 (P-0005, P-0101): a capped lane holds the errand,
  lane state lives in the catalogue, and unknown model names refuse with the nearest.
