## core · unversioned · 2026-12-10 — the core has a Python machine, one resolver and `ymir doctor`

### Why

Plan 318 moves Ymir's work from shell scripts into one typed core, and nothing of that core existed: no
root `pyproject.toml`, no lock, no pinned interpreter. Every script found its own paths. And a seat could
be broken in ways nothing said out loud: a clone thousands of commits behind origin, a systemd unit
restarting thousands of times because its script had moved, a record door not answering.

### What changed

- `pyproject.toml`, `.python-version` (3.14) and `uv.lock` at the root. The wheel holds `ymir/` and the
  existing engine `src/ymir_runtime/`. The build backend is **hatchling**: it maps two packages under two
  roots into one wheel, and `uv_build` takes one module root. `src/pyproject.toml` is unchanged.
- `ymir/resolve.py`: the one resolver in the core — tree root (walk up to `.pi` + `RULES`, never `..`),
  source clone, home and its shelves (ported from `bin/vault/hoard-lib.sh`), runtime pin, state, fleet
  registry, every port with one default, record-door and a2a addresses.
- `ymir doctor`: currency, units, record doors, a2a, arm, one-home. TOON output, exit 1 on `FAIL`/`STALE`.
- `bin/ymir`: a one-line shim to `uv run … ymir`.
- `bin/gates/checks.d/9270-pytest.sh` runs `tests/core/`; the CI gate installs uv.
- `bin/engine/release.sh build` runs `uv sync --frozen --no-dev` in the finished release, and marks the
  release proved only after it. A machine without uv prints a `SKIP` line and builds as before.

The shell resolvers stay as they are; they are replaced family by family (plan 318 §6 step 6).

### Proof

`uv run --frozen pytest` — the tests were written first and run against stubs (70 failing), then passed.
`bin/ymir doctor` was run on three machines of a real fleet; the outputs are in the pull request.

## CHANGE LOG

- **2026-12-10** — written with the change.
