# desktop-verify probes Electron without the sandbox

**Date:** 2026-12-12 · **Component:** desktop · **Found by:** the heart's update loop. Main `534588e7` passed its
proof, then the flip was refused: `release-health` row `desktop` read "resolved …/electron but it does not answer
--version".

## What broke

`bin/desktop/desktop-verify.sh` proved the Electron runtime by running `electron --version` with the sandbox on.
In a per-user install, `chrome-sandbox` is not root-owned with mode 4755, so Electron aborts: "The SUID sandbox
helper binary was found, but is not configured correctly". `release-health.sh` reads that line as a missing runtime
and refuses the release. `release.sh` fixed the same probe on 2026-11-20; `desktop-verify.sh` never got the fix.

## The fix

The probe asks the version file the package ships (`dist/version`) first. Failing that, it runs the binary with the
sandbox off (`ELECTRON_DISABLE_SANDBOX=1 … --version --no-sandbox`), the same order `release.sh` uses. An Electron
that answers neither way is still refused.

## Test

`bin/desktop/tests/test_verify_sandbox_probe.sh` runs the real `check_runtime` against a stand-in Electron that aborts
like the sandbox does: 4 of 4 pass, and main's copy fails 2.
