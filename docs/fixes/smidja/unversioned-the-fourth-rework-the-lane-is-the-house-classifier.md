## smidja · unversioned · 2026-12-11 — the factory's lane is the house's one local-model rule

The judge of #1028 (fifth round, head `75f858e62`): `src/ymir_runtime/factory.py` kept its own local-provider list
(`_LOCAL`, a prefix match on `llama`, `ollama`, `lmstudio`, `local`). It disagreed with
`harness.LOCAL_PROVIDER_HINTS`, the rule the seat record's `model_local` is written from: `apodex/x` was online to the
factory and local to the seat, while `lmstudio/x` and `localai/x` were the reverse. So `pick_model` could take a local
model as the online lane, and a run's lane could contradict its seat (RULES/07-A: resolve, never restate).

### What changed

- `src/ymir_runtime/harness.py`: the rule is one function, `model_is_local(model)`. `HarnessSelection.is_local` calls
  it, with the same behaviour as before.
- `src/ymir_runtime/factory.py`: `_LOCAL` is gone; `factory.is_local` calls `harness.model_is_local`.

### Proof

- `python3 -m unittest ymir_runtime.tests.test_factory ymir_runtime.tests.test_seat ymir_runtime.tests.test_harness`
  (from `src/`): 91 tests, OK. New: `test_the_lane_is_the_house_classifier` checks that `factory.is_local`, the
  selection's `is_local` and `harness.model_is_local` agree on `apodex/x`, `lmstudio/x`, `localai/x`, `llama-swap/m`,
  `ollama/m`, an online model, a bare name and the empty string, and that every hint reads as local.

## CHANGE LOG

- 2026-12-11 — forseti (the heart's PR loop), for the operator. Source: the judge's verdict on PR 1028, head
  `75f858e62`.
