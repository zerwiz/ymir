# `home-sync ship` carries the vault

**Component:** vault · `bin/vault/home-sync.sh`

## What was wrong

`home-sync.sh ship … hodd/secrets/platform.env.age` failed with `git add failed`. The vault file is tracked in the
home, but its folder is in the home's ignore list, and a plain `git add` refuses any path under an ignored folder. A
sign-in that shares a new grant with the fleet ships exactly that file, so the grant stayed on one machine.

## What changed

`ship` adds each named path on its own. A path git already tracks is added with `-f`, because it is already in the
home's history. An untracked path under an ignored folder is still refused, so nothing new under an ignored folder
enters the home by this door. A failure names the path.

## Proof

`bin/vault/tests/test_home_sync_tracked_ignored.sh`: a tracked file under an ignored folder reaches origin, and an
untracked one is refused and does not. `test_home_sync_dirty_tree.sh` still passes.

## CHANGE LOG

- 2026-11-30 — review-mend: added missing heading for #987
