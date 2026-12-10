# A vanished worker is seated again

A worker runs in a pane. If the pane or the agent inside it dies while the work is unfinished, the engine starts
the worker again and tells the helm.

## What you see

- One wake line to the helm: which errand vanished, where it was, and the pane it is in now.
- The errand's status reads `working: re-seated …`.
- If it cannot be brought back, the status reads `failed:` and the line says why.

## The rules

| Rule | Why |
|---|---|
| It is noticed within one cycle of the arm, a few seconds. | A dead worker does nothing until someone sees it. |
| It is re-seated **once**. | A worker that dies twice has a fault a person or the fleet mender must look at. |
| It starts from its own branch, and is told to read what is already there. | Committed work is not done again. |
| An errand that was stopped on purpose, or that filed its report, is left alone. | It is finished. |
| If the pane backend does not answer, nobody is judged dead. | Silence is not death. |

## By hand

`bin/engine/ymir-engine.sh reseat <errand-id>`

## CHANGE LOG

- 2026-12-10 — first version.
