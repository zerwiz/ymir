## smidja · unversioned · 2026-12-10 — the third rework answers the judge's item

### Why
The judge at head `bbaa39544e35` returned NEEDS-REWORK on pull request #1028 with one item: the smithy's fallback
model was still a shipped value. `smidja/smidja_modules/agents.py:39-42` read
`SMIDJA_FALLBACK_MODEL_PI` / `SMIDJA_FALLBACK_MODEL_OPENCODE` through `os.environ.get` with a **model id as the
default** — the same class of fault as the last rework's item 1 (`subagents.ts`) and of `factory.py`'s provider
default. RULES/07-A: a model id is a claim about someone else's machine, and shipped code may not carry one as a
value, defaults included.

### What changed
- `smidja/smidja_modules/agents.py` — `FALLBACK_MODEL_PI` and `FALLBACK_MODEL_OPENCODE` default to `""`. Empty is
  already the documented "no retry": `_fallback_model()` returns `None` and the send path never leaves the configured
  model. The seat names the fallback: `src/ymir_runtime/factory.py` `run_env()` sets `SMIDJA_FALLBACK_MODEL_PI` from
  the operator's own `SMIDJA_LOCAL_MODEL`, so a seated run still has one when the operator picked it, and none when
  they did not. The block comment now says that instead of naming Nemotron as "the always-available fallback"; the
  examples it keeps are placeholders (`opencode/<model>`, `openrouter/<vendor>/<model>`), which RULES/07-A allows in
  prose. The retry comment at the dispatch site no longer claims the fallback is always there.
- `tests/test_smidja_gate.py` — `FallbackModel` pins both halves: an AST read of the module proves every
  `FALLBACK_MODEL_*` is `os.environ.get(<NAME>, "")` (no model id as a value, and both names exist), and the
  behaviour test proves an empty fallback yields no retry while a named one is used once and never twice.

### Proof
```bash
python3 -m unittest tests.test_smidja_gate -v     # 5 tests, OK (uv present: no skips)
bash .agents/skills/galdr-ymirsystem/scripts/compliance-check.sh   # config row PASS
bin/gates/guards/fixes-guard.sh --check           # ok — the record speaks to the change
```

### Records
- `docs/fixes/smidja/unversioned-the-third-rework-answers-the-judge-s-item.md` (this note)

## CHANGE LOG

- **2026-12-10** — written with the third rework, from the judge's verdict at head `bbaa39544e35`, PR #1028.
