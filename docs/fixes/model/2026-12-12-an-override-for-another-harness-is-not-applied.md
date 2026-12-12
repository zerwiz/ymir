## model · 2026-12-12 — an override for another harness is not applied, so the review seat stands

### Why

`review-seat.service` on the heart failed every run: `review-seat: no model resolved for the pi review seat —
bin/model/agent-model.sh forseti --harness pi --explain`.

A hand-written drop-in on the heart (`review-seat.service.d/30-approved-model.conf`, 2026-11-21) sets
`YMIR_FORSETI_MODEL=opus` with `YMIR_FORSETI_HARNESS=claude`: the choice for the per-PR Claude judge. The keeper,
however, seats a pi reviewer and asks `agent-model.sh forseti --harness pi`. The resolver applied the Claude override to
the pi question and refused it: `YMIR_FORSETI_MODEL names 'opus', which this seat's catalogue does NOT list`. Run by
hand without the drop-in, the same question resolves (`opencode-go/deepseek-v4.1-flash`, the fleet default).

### What changed

`bin/model/agent-model.sh`: `YMIR_<AGENT>_MODEL` is paired with `YMIR_<AGENT>_HARNESS`. When both are set and the
caller asks for a different harness (`--harness`), the override is set aside with a line on stderr (`… is for harness
claude …; this asks for pi — not applied`). It is still honoured where its own harness is asked.

### Proof

`tests/test_agent_model_claude.sh`: 19 passed. The two new rows (set aside for pi, honoured for claude) fail on the old
resolver.
