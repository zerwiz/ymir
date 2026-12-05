# Engine: the pin stops going dirty on its own

**2026-12-05.**

## Why

`package.json` allowed install scripts for three Electron versions (`43.7.3`, `33.4.11`, `43.8.9`), but the lock file
holds only `43.8.9`. npm prunes `allowScripts` entries that match nothing, so every install on a pin rewrote
`package.json` and left the pin "dirty". `bin/engine/runtime-deploy.sh` rightly refuses a dirty pin, so Gróa refused
to move the runtime (fault `state/groa/faults/2026-12-05-runtime-dirty-pin.md`).

## What changed

The two stale entries are gone from `package.json`. Only the version the lock file installs remains, so an install no
longer changes the file.

## Tests

The pin's own diff (`git -C ~/ymir-runtime diff package.json`) is exactly this change, written by npm. After this
merges, a fresh release installs with no change to `package.json`.
