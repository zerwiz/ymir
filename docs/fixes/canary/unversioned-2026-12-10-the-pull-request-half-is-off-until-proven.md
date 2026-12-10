## canary · unversioned · 2026-12-10 — the pull request half is off until a live cycle proves it

The judge's review of PR #1033 found the canary armed its pull-request half every hour by default, though no live
cycle had yet passed brief, review and merge. On the overloaded heart that is one worker and one judge per seat per
hour (plan 392, open item 2). The canary's ExUnit suite also ran in no gate, and the capability register was stale,
so `whole-tree` was red.

### What changed

- `systems/canary/lib/ymir_canary/config.ex`: `deliver_every` defaults to `0`, both in the struct and in the
  `YMIR_CANARY_DELIVER_EVERY` fallback, so the pull-request half is off until someone sets it.
- `docs/features/fleet-canary.md` says so, and lists `YMIR_CANARY_DELIVER_EVERY` under *Settings*.
- `.agents/tests/canary.test.sh` runs `mix test` in `systems/canary`, or prints SKIP where there is no `mix`.
  `bin/gates/checks.d/9280-canary.sh` wires it into the gate.
- `.agents/assets/agents/capabilities.md` was regenerated; it now names the canary folder.

### Proof

- `bash bin/gates/capabilities.sh --check` → `current (70 door rows)`.
- `bash .agents/tests/canary.test.sh` on the heart → SKIP (no Elixir on this seat).

### Still owed

The judge's item 3, one live cycle through brief, review and merge, is not run here. With the pull-request half off
by default, that proof belongs to the change that arms it on a seat.

## CHANGE LOG

- 2026-12-10 — written by the heart's PR loop (forseti), on the judge's four items for PR #1033.
