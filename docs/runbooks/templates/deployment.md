# Deploy a change

A template. Copy it into your own home and fill in each `<…>`.

## When to use

A merged change must reach a running system.

## Before you start

- The change is merged and its checks are green.
- You know the last good release id, so you can go back.
- Nobody is on a call on the target machine.

## Steps

1. Build the release: `bin/engine/release.sh build --ref main`.
2. Switch to it: `bin/engine/release.sh flip <sha>`.
3. Restart only the services this change touches: `<service names>`.

## Check it worked

- `bin/engine/release.sh status` names the new release.
- `bin/agents/eir-doctor.sh` shows no new red surface.
- The thing you changed works in the real window.

## If it fails

- Switch back: `bin/engine/release.sh flip <last good sha>`.
- Write what failed in a fix note before trying again.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
