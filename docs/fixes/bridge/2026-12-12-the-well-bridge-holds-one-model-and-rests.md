# The well bridge holds one embedding model and lets it rest

**Date:** 2026-12-12 · **Component:** bridge · **Found by:** plan 409 §5 (the lean house), the round's second app

## What broke

The well bridge (`bin/bridge/mimir-bridge.py`) was the biggest single Ymir process: 650 MB and 96 threads on a
28-core seat, 665 MB on the heart while the heart had 2.2 GB in swap.

- **One model per agent.** The engram engine builds its own embedding model for every `Engram` instance, and the
  bridge keeps one instance per agent scope. Every agent that wrote to the well loaded its own copy: about 126 MB and a
  thread pool each. A seat with four writers held four models.
- **A thread per core, three times over.** ONNX, OpenBLAS (numpy) and rayon (the tokenizer) each start one thread per
  core. On a 28-core seat that is over 80 threads for a bridge that embeds one sentence at a time.
- **The model never rests.** A well nobody asks for hours still holds the model.
- **A whole file re-read.** The dedup check re-read the whole episode log (1.8 MB and growing) every time another
  writer appended a line.

## The fix

- A new module, `bin/bridge/well_model.py`, replaces the engine's `Embedder` (before the engine is imported) with a
  factory that hands every `Engram` in the process one shared embedder per model. The engine's embedder embeds under
  its own lock, so one serves all scopes safely. A second, third or fifth scope now costs nothing. The well's MCP door
  (`well-mcp`) can use the same module.
- The model's ONNX threads are capped at 4 (`MIMIR_EMBED_THREADS`, 0 keeps the engine's default); OpenBLAS at 1 and
  rayon at 2, each only where the seat has not set its own.
- A keeper thread lets the model go after `MIMIR_EMBED_IDLE_S` seconds unused (default 600), under the embedder's
  lock, and hands the freed memory back with `malloc_trim`. The next embed loads it again in about 0.2 s.
- The log's hashes are read from the last offset. A log that was replaced or shrank is read whole; a half-written last
  line waits for the next look.
- `mimir` declares its budget in `config/units.yaml`: `{ memory_mb: 320, idle_cpu_pct: 1 }`.

## Measured (a scratch copy of the well, this seat)

| | Before | After |
|---|---|---|
| One scope, after a recall | 266 MB, 70 threads | 265 MB, 7 threads |
| Two scopes | 393 MB, 83 threads | 265 MB |
| Rested (no use for 10 min) | never rests | 97 MB |
| Idle CPU | 0 % | 0 % |

The one model's own size was also tried: ONNX's lower optimisation levels and disabling weight prepacking save at most
17 MB and cost 40 % to 120 % in speed, so they were left alone.

## Test

`bin/bridge/tests/test_mimir_bridge_lean.sh` (gate `mimir-bridge-lean`): a stand-in engine proves one model for four
scopes, the thread cap, the rest and the reload, and the log's tail read; where the real engine is installed, the
real bridge is held to its budget line (memory in use, memory at rest, idle CPU).

## After merge

The heart and every seat run the bridge from the pin under `mimir.service`, so it takes effect when the pin moves and
the helm restarts `mimir.service` (`systemctl --user restart mimir.service`). This errand restarted nothing.

The numbers: `docs/performance/mimir-bridge.md`.
