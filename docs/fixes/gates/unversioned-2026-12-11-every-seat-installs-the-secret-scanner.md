## gates · unversioned · 2026-12-11 — every seat installs the secret scanner

### Why

The council's ruling of 2026-12-11 (entry 01-012, blocker): `bin/gates/secret-scan.sh status` said
`gitleaks is not on PATH — nothing was scanned`. Only CI installed gitleaks. No installer did, and the
pre-commit hook passed without a word when the binary was absent.

### What changed

- `bin/engine/gitleaks_ensure.py`: installs gitleaks 8.30.1 (the version CI pins) into `~/.local/bin`
  after its SHA-256 matches. Linux and WSL2, and macOS, x86_64 and arm64.
- `bin/engine/ymir-install.sh` runs it for every role and names `gitleaks` as missing when it fails.
  `bin/fleet/fleet-ensure.sh ensure` runs it too. `bin/engine/prereq-ensure.sh gitleaks` is the door.
- `bin/gates/secret-scan.sh` looks for the pinned binary before `PATH`, so a unit or an ssh command
  finds it. `status` names the binary's path.
- `.githooks/pre-commit` says that the scan was skipped when there is no gitleaks.

Native Windows has no layer of its own here: Ymir runs there inside WSL2, which takes the Linux build.

### Proof

`python3 bin/engine/tests/test_gitleaks_ensure.py`. On a seat: `ensure`, then `secret-scan.sh status`,
then a staged made-up token: `secret-scan.sh staged` reports `leaks found: 1` and exits 1. The outputs
from each machine are in the pull request.
