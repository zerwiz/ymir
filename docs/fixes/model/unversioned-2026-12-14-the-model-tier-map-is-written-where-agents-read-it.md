# The Claude tier map is written where agents read it

**Component:** model · **Date:** 2026-12-14

**Symptom.** A 7-day usage count across the seats found most Claude usage on Opus, for work Sonnet or Haiku can do.

**Cause.** Harness default models and two role rows named Opus, and no document said which work belongs to which
tier. No code path hardwires Opus: a Claude worker without a row already takes Sonnet unless `--effort` is heavy.

**Fix.** `.agents/assets/agents/contract/models.md` now carries the tier map and where each default is set. The role
rows and harness settings live in each operator's home and machines, not in this repository.

**Check.** `bin/model/agent-model.sh sindri --json` on a seat whose builder row runs on Claude shows the Sonnet id.
