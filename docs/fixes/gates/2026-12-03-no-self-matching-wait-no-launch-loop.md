# No self-matching wait, no launch loop: two gates and a pre-tool seatbelt

## What went wrong

Two helper shells of the form `while pgrep -f "<words>"; do sleep N; done` looped forever on a dev box:
`pgrep -f` reads every full command line, and the shell that runs the loop holds `<words>` in its own. A
skill told agents to test the herdr server with `pgrep -f 'herdr server'`, which answers "running" from the
asking shell alone. At the same time an app's start.sh handed back to `ymir-app`, which ran that start.sh
again, forever.

## What changed

- `bin/gates/checks/pgrep-self-match.py` holds one rule: a `pgrep -f` pattern, read as pgrep's regex, must not
  match the text it runs in (an agent's command, a skill's line, a script's own path). It runs from Claude's
  pre-tool seam (`claude-pretool.sh`, exit 2 with the fix in the message) and as gate `no-self-matching-wait`
  over every tracked script, skill and doc. Deliberate quotes go in `bin/gates/registers/pgrep-self-match-exempt.tsv`
  with a reason. The skill line now reads `pgrep -f '[h]erdr server'`.
- `bin/apps/launch-loop-check.sh` fails any app launcher (start.sh or app.yaml `launch:`) that calls `ymir-app`
  without honouring `YMIR_APP_LAUNCHING`; gate `no-launch-loop` runs its test and ymir-app's own.
- Not yet: Pi's tool-call seam (`.pi/extensions/syn-turnend-guard.ts`) does not call the new check. That
  extension is governed by RULES/13 and its load gate, and is left for its own change.

## Proof

`bin/gates/tests/test_pgrep_self_match.sh`, `bin/apps/tests/test_launch_loop_check.sh`,
`tests/test_ymir_app_no_relaunch.sh`; the three gates PASS through `ci-verify.sh`. Run live on the dev box,
the launch-loop check names the installed Óðrerir `start.sh:22` until the Óðrerir fix is installed.

## CHANGE LOG

- 2026-12-03 — written with the gates.
