# The cheap step runs on the fleet's own local model

**Component:** model · **Date:** 2026-12-25 · **Plan:** 429 (measure 3)

**Symptom.** Triage, a report summary, a wake's class and a canary reading each cost a cloud prompt, though they need
a few lines of reading and no judgement.

**Fix.** New door `bin/model/cheap-step.py <task>` (text on stdin): `triage`, `summarise`, `classify-wake`,
`propose-line`, `read-canary`. It asks the rail `bin/model/rail-resolve.sh` names, with the model families the home's
`config/cheap-steps.json` prefers (example: `config/cheap-steps.json.example`; the script names no model). Exit 4
means no local model answered, so the caller keeps its cloud road (Haiku by the tier map).

**The bounds, each tested.** A text that carries a secret is refused (exit 3) and never sent. The endpoint must be
loopback or a tailnet address. There is no approving task, so a local model proposes and a judge decides; a label
task's answer is clamped to its labels, and a wake is never classed `voice` (P-0176). The ledger
(`state/cheap-steps.jsonl`) keeps counts, model and tokens, never the text.

**Tests.** `bin/model/tests/test_cheap_step.py`, gated as `cheap-step` (`9390`).

**Remains.** Wiring each existing caller (the wake drain, the report summariser, the canary) to call the door first
is each caller owner's one-line change; the door and its ledger are what this adds.

**Home contract.** `.agents/home-contract.yaml` gains the optional seeded row `config/cheap-steps.json` (template `cheap-steps.json.example`), so a seat's home can name its families.
