## agents · unversioned · 2026-12-12 — agents find what the house has, in every harness

### Why
Measured 2026-12-12 on one seat:

- `skill-find.sh` matched the whole query as one literal phrase, so "model testing", "batch pr", "gather branches", "merge many prs", "delete old branches" and "wake queue" found nothing although the skill or door existed. It now needs every word in any order, ranks skills and capability cards together, and names the three closest when nothing carries every word. Three cards gained the words an agent uses.
- The root `ymir` skill was linked for Claude only. It is now linked into the Codex, OpenCode and Hermes skills folders too (pi reads `~/.agents/skills` itself), and `harness-extensions-install.sh --check` reports a harness without it as `absent`. Codex already listed it through `~/.agents/skills`; with both, it lists it once (proved in a throwaway HOME).
- `--adopt-box` refused a folder whose name the box already held, so `--root-check` stayed stale for ever. The older box copy is now moved whole to `box-superseded/` and the newer one takes the name; an identical copy is removed. Nothing is lost.
- Hermes stayed `stale` after its own remedy, for two reasons. The seat passed strings JSON-encoded to `hermes config set`, which stored the quotes, so every corrected url drifted again. And its check refused a packet list naming the release the pin resolves to, which is how root configs spell it (PR #1044). Strings now go as they are, that spelling is accepted, and a list naming another tree is re-pointed by the seat.

The pi row of the install check, printed twice before, is printed once.

### Files
- `bin/agents/skill-find.sh`
- `bin/agents/skill_rank.py`
- `bin/agents/skill-index.sh`
- `bin/seat/harness-extensions-install.sh`
- `src/ymir_runtime/hermes/seat.py`
- `bin/forge/gather.sh`
- `bin/forge/reap.sh`
- `bin/voice/rodd-arm.sh`
- `.agents/assets/agents/contract/manual-and-rules.md`
- `.agents/tests/skill-find-words.test.sh`
- `.agents/tests/skill-index.test.sh`
- `src/ymir_runtime/tests/test_hermes_seat.py`

## CHANGE LOG

- 2026-12-12 — filed with the errand `sindri-agents-cannot-find-what-95aebe76`.
