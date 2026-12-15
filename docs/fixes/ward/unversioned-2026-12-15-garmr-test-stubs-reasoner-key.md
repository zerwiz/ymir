## ward · unversioned · 2026-12-15 — the garmr test carries its own reasoner key

`.agents/tests/garmr.test.sh` set only `YMIR_HOME`, so the ladder's `_auth_key()` read the runner's absent `~/.pi/agent/auth.json` and the online rung failed on CI.

### What changed

- The test sets `HOME` to its temp home and writes a test-only auth entry for `opencode-go` before the stub-reasoner ladder cases.

Test: run with `env -i PATH="$PATH" HOME=/tmp/cihome ...` — all assertions pass.
