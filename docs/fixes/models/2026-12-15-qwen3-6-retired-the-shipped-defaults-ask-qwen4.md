# Qwen3.6 is retired: the shipped defaults ask Qwen4

**What was wrong.** Qwen3.6-35B-A3B was retired from the rails in favour of Qwen4-35B-A3B, but shipped
defaults still asked for it: the fleet work modes, the Garmr advisor's fallback, the Snotra talk loop,
the room squad, the mill worker and three example configs. A rail that no longer lists a model answers
those requests with an error.

**The repair.** Each default now names `qwen4-35b-a3b@iq2_xxs-mtp`. The mill worker reads `MILL_MODEL`,
so a seat whose rail serves another model names it there instead of editing the script.

**Test.** `.agents/tests/retired-model-defaults.test.sh`.
