## agents · unversioned · 2026-12-04 — a dead or unpermitted worker seat wakes the helm, and can be revived

A worker pane that closed or died went unnoticed (seen 2026-12-01, 02 and 04). After a reboot herdr restored workers
with `claude --resume <id>` only, without `--permission-mode dontAsk --settings <errand>.claude-settings.json`, so nine
revived workers were refused every tool while their panes looked alive.

### What changed

- `bin/agents/eindri-wake-lib.sh` — `eindri_kind_delivered` and `eindri_mark_kind` read and write only the ledger file of
  one kind. The old check also honoured the legacy `eindri-done/<id>.md` marker, which any earlier delivery of the same
  errand writes, so a seat that had once sent a question or a report could never again be reported dead.
- `bin/agents/eindri-liveness.sh` — the dead-seat wake uses the strict ledger. A new verdict, `NOPERM`, names an alive
  Claude seat whose process lacks its permission mode and settings, and wakes the helm once with the command that mends it.
- `bin/agents/eindri-revive.sh` (new) — `check`, `revive` and `sweep [--revive]`. `revive` stops the permissionless
  session and starts it again in the same pane with `--resume <session> --permission-mode dontAsk --settings <file>` and a
  "continue" message. A gone pane names the road: a new seat through `eindri-start.sh`.
- `bin/time/nornir-job-eindri-liveness.sh` and a row in `config/cron.yaml.example` — the sweep runs every five minutes,
  not only inside the arm's handoff cycle.

### Proof

`bash bin/agents/tests/test_eindri_revive.sh` uses a fake herdr and a fake errand: a seat with its flags is ok, a bare
`--resume` is unpermitted and wakes the helm once, the revive line carries the original flags, a closed pane wakes the
helm even after an earlier delivery, a gone pane is not revived, and a closed errand is skipped.
