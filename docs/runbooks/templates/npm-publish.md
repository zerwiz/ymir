# Publish a release to npm

A template. Copy it into your own home and fill in each `<…>`.

## When to use

A version of the package must go out.

## Before you start

- You have the operator's word for this release.
- Every wanted pull request is merged and the gate is green.
- The publish token is sealed. It is never printed.

## Steps

1. Set the version inside the release pull request, never after the merge.
2. Run the dry run: `bin/engine/ymir-release.sh npm <x.y.z>`.
3. Publish with the same command and `--yes`.
4. Tag the release.

## Check it worked

- The registry shows the version.
- A clean-home install runs on two machines.

## If it fails

- A published version is never reused. Fix forward with the next patch.
- If the token was shown anywhere, rotate it.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
