## gates · unversioned · 2026-12-10 — a key named twice in one contract row is refused

`.agents/home-contract.yaml` is the list of files the runtime reads from the operator's home: one row per file, each
row carrying a path, a kind, a template, a door, whether it is required and why. It can be broken in a way no ward
could see.

### What happened

A new row for the reap watch's `config/reap-repos.txt` was spliced into the **middle** of the `config/cron.yaml` row.
YAML keeps the last value of a key named twice, so the parser read `config/cron.yaml` as having no door, no `required`
and no `why`, and read `config/reap-repos.txt` as `required: true` wearing the schedule's `why`. `home-contract-guard`
passed the whole time — every row it saw still had a path, a kind and a template, so no rule it knows was broken. The
fault was found by a reader, in the file, by eye.

### What changed

- `bin/gates/checks/home-contract-check.sh` — a row that names one key twice is a finding, naming the line, the key and
  the row's number. It is judged where the shape already is: the same block-walking awk that refuses a line the parser
  cannot read, so there is still ONE reader of the contract.
- `docs/fixes/forge/unversioned-2026-12-10-the-base-is-named-and-landed-is-the-patch.md` — the row is whole again and
  the same splice one row above (`config/models-allowed.yaml`'s `why` had been taken into the `config/smidja.env` row)
  is mended with it; `tests/test_home_contract_parse.sh` reads the contract with a strict parser that treats a repeated
  key as a finding. That test proves the contract as it stands; this ward refuses the next splice before it ships.

### Proof

- `bash bin/gates/checks/home-contract-check.sh check` — clean, 76 rows.
- The same check on the contract with the splice put back reports three findings (`door`, `required`, `why` named twice
  in row 37) and exits 1.
- `bash tests/test_home_contract_parse.sh` — passes.
- `bash bin/gates/guards/home-contract-guard.sh` — clean.
