# A vanished worker is seated again

A worker runs in a pane. If the pane or the agent inside it dies while the work is unfinished, the engine starts
the worker again and tells the helm.

## What you see

- A dead worker that cannot be re-seated raises one wake line that names the errand, its pane and what it left.
- One wake line to the helm: which errand vanished, where it was, and the pane it is in now.
- The errand's status reads `working: re-seated …`.
- If it cannot be brought back, the status reads `failed:` and the line says why.

## The rules

| Rule | Why |
|---|---|
| It is noticed within one cycle of the arm, a few seconds. A seat launched less than a minute ago is given that minute. | A dead worker does nothing until someone sees it. |
| One death wakes the helm once. | A second line about the same death is noise. |
| It is re-seated **once**. | A worker that dies twice has a fault a person or the fleet mender must look at. |
| It starts from its own branch, and is told to read what is already there. | Committed work is not done again. |
| An errand that was stopped on purpose, or that filed its report, is left alone. | It is finished. |
| If the pane backend does not answer, nobody is judged dead. | Silence is not death. |

## By hand

`bin/engine/ymir-engine.sh reseat <errand-id>`

## CHANGE LOG

- 2026-12-10 — first version.
- 2026-12-12 — errand `wave1-1-10-pane-death-wake`: one wake for every dead pane, also for seats that are not re-seated; the arm service finds herdr.
