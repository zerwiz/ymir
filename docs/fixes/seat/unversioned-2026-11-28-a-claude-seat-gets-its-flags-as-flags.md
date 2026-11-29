## seat · unversioned · 2026-11-28 — a Claude seat gets its flags as flags

On a herdr whose `agent start` cannot take the seat, `herdr-run.sh` types the launch into the pane. It typed
herdr's own `--` separator along with the harness arguments, so the line read
`claude -- --permission-mode dontAsk … -- "<brief>"`. Everything after the first `--` is positional: the worker's
prompt became `--permission-mode`, and neither `dontAsk` nor the settings file was applied.

### What changed

- `bin/seat/herdr-run.sh` — the pane-run road drops a leading `--` from the model arguments. The `agent start`
  road still passes it.

### Proof

`bash bin/seat/tests/test_seat_launch_and_names.sh` runs the typed line against a stand-in `claude` and reads the
arguments it was given.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
