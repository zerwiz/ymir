## gates · unversioned · 2026-12-10 — the cd seatbelt judges where a cd lands

`bin/gates/checks/syn-cd-pretool-check.sh` refused any command holding `cd ` and later `/../`, wherever it led.
The agent audit of the platform focus counted 318 such refusals, most of them a script finding its own repository.

### What changed

The seatbelt resolves each `cd` target. It refuses only a target with a `..` step that lands outside the home
folder, the checkout, the temporary and mount folders. The refusal names where it would have landed. The example
commands in the harness-integration pages use a target that is refused from any folder.

### Proof

`cd src && python3 -m unittest ymir_runtime.tests.test_cd_seatbelt`

## CHANGE LOG

- 2026-12-10 — written with the errand that built the figures the agent audits called for.
