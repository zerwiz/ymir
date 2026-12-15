## hoard · unversioned · 2026-12-15 — the home-write-guard test exports its fixture home

`bin/vault/tests/test_home_write_guard.sh` relied on the caller's default home when git ran the installed hook. On CI (`/home/runner/Documents/ymirhome` absent) the hook failed before the guard could name the owner.

### What changed

- The test exports its fixture `YMIR_HOME` and clears seat override variables for the whole run.

Test: run with `env -i PATH="$PATH" HOME=/tmp/cihome ...` — every case passes.
