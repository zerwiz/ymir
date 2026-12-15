# Qwen3.6 is retired: the shipped defaults ask Qwen4

**What was wrong.** Qwen3.6-35B-A3B was retired from the rails in favour of Qwen4-35B-A3B, but shipped
defaults still asked for it: the fleet work modes, the Garmr advisor's fallback, the Snotra talk loop,
the room squad, the mill worker and three example configs. A rail that no longer lists a model answers
those requests with an error.

**The repair.** Each default now names `qwen4-35b-a3b@iq2_xxs-mtp`. The mill worker reads `MILL_MODEL`,
so a seat whose rail serves another model names it there instead of editing the script.

**Follow-up (RULES/07-A).** A model id is not a default in code. `bin/fleet/work.py` now resolves its
local roles and forge lane from `YMIR_LOCAL_MODEL`, else pi's own llama-swap default, else the first model the
live rail lists. `room-squad.sh` takes `default_model` from `config/agents.yaml` and refuses with a plain
message when there is none.

**Test.** `.agents/tests/retired-model-defaults.test.sh`.

## CHANGE LOG

- **2026-12-15** — Eindri (rework-1290): the local roles resolve the seat's model instead of naming Qwen4; judge's item 5 on pull request 1290.
