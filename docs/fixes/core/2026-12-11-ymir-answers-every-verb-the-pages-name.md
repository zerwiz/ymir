## core · unversioned · 2026-12-11 — `bin/ymir` answers every verb the pages name

### Why

The feature pages say `ymir sessions`, `ymir work`, `ymir projects`, `ymir hermes seat`, `ymir doctor hermes` and
`ymir wait-worker`. `bin/ymir` knew only `doctor` and answered `invalid choice` to the rest. Those verbs lived only in
the npm launcher (`bin/engine/ymir.js`). And on a seat whose `uv` sits in `~/.local/bin`, a non-login ssh shell could
not start `bin/ymir` at all: `exec: uv: not found`.

### What changed

- `ymir/cli.py` registers each verb and hands it, with every word after it, to the door that already does the work.
- `bin/ymir` and the release's `uv sync` also look in `~/.local/bin` for `uv`.

### Proof

`tests/core/test_cli.py` runs `bin/ymir <verb> --help` for all six.

## CHANGE LOG

- **2026-12-11** — written with the change.
