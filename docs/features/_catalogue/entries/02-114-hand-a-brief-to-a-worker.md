---
section: agents-work-collaboration
---
| Collaboration | **Hand a brief to a worker — `eindri-send`** (`bin/agents/eindri-send.sh` · [how-to](docs/features/hand-a-brief-to-a-worker.md)) | Plan 293 part 5. One door to put a line in front of a seated worker here or on another machine, and the three things a runbook paragraph could not enforce: it **reads the input box first and refuses when it holds text** (never clears it — those words may be the Allfather's; a full box on the arm holder's own pane is delivered by its wake queue instead, and any other full box stays a refusal), it **stamps every line** with who sent it, from which pane and which machine, and after sending it **waits then asks three witnesses** — `herdr agent get`, the screen, and the box — pressing Enter when the words stand typed but unsent, sending once more only when the line was lost, and doing neither when it cannot tell. A far machine is probed, never assumed: `agent prompt` where herdr has it, `agent send` + `pane send-keys … Enter` on 0.7.x, and the machine's road comes from the home's fleet registry. Reads the box with `bin/seat/herdr-editor.py`. Proved by `bin/agents/tests/test_eindri_send.sh` (54) and `bin/seat/tests/test_herdr_editor.sh` (8) | [docs/features/hand-a-brief-to-a-worker.md](docs/features/hand-a-brief-to-a-worker.md) |

## CHANGE LOG

- 2026-11-14 — added with the door (plan 293 part 5).
- 2026-12-11 — forseti (the heart's PR loop), for the operator: the full-box exception for the arm holder's own pane
  (its wake queue delivers the line; every other full box stays a refusal), and the test count from 28 to 54. Why: a
  judge's verdict was refused by a full box and never arrived. Source: the judge's verdict on PR 1038.
