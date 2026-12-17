# 2026-12-17: utgard-remote resolves the home through the one resolver

**Component:** forge (`bin/forge/utgard-remote.sh`) · **Found by:** `bash bin/gates/guards/defaults-guard.sh check bin/forge/utgard-remote.sh` on PR 1296 (it flags the `origin/main` file as "uses the home, never resolves it")

## What was wrong

`bin/forge/utgard-remote.sh` read `YMIR_HOME_DIR="${YMIR_HOME:-$HOME/ymir-home}"` — a guessed default home.
`defaults-guard` refuses a script that uses the home without calling `ymir_home_root` (Rule 07).

## The fix

Source `bin/vault/hoard-lib.sh` and call `ymir_home_root YMIR_HOME_DIR`. The test’s `YMIR_HOME` override still wins.

## Proof

- `bash bin/forge/tests/test_utgard_remote.sh` → ok=10 fail=0
- `bash bin/gates/guards/defaults-guard.sh check bin/forge/utgard-remote.sh` → exit 0, none for `bin/forge/utgard-remote.sh` at head; on the `origin/main` file it flags `bin/forge/utgard-remote.sh` — "uses the home, never resolves it"
