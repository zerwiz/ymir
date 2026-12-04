# The fix step had no return address, so it could never seat a worker

**Date:** 2026-12-04 · **Component:** forge (`rework-spawn`, the FIX step of `judge-merge`)

## What was wrong

`bin/forge/rework-spawn.sh` seats the worker that answers a judge's NEEDS-REWORK, and the first proof of it was a
stub's: `bin/forge/tests/test_rework_spawn.sh` replaces the spawn road with a script that checks the brief. A stub can
prove a brief; it cannot prove the door that reads it, and the real door refused before it could seat anything.

`einherjar-spawn.sh` resolves a **return address** before it seats a worker (`reply-to.sh resolve`), and a rework is
reached from a clock — `review-watch` / `judge-merge` under Nornir — where there is no pane, no interactive session
variable, no `YMIR_REPLY_TO` and no arm owned by that shell. `reply-to.sh` then refuses with **exit 2**, the spawn
exits 2, and `rework-spawn` printed `the spawn failed (exit 2); the item stays for a person`. Every NEEDS-REWORK on a
machine with no interactive seat went straight back to waiting for a person, which is the hole the step was written
to close.

## How it was measured

    $ env -u YMIR_REPLY_TO -u HERMES_SESSION_ID -u HERDR_PANE_ID YMIR_REPLY_TO_ARM_HELD=0 \
        bash bin/agents/reply-to.sh resolve
    refused: this ask carries no return address — pass --reply-to <kind>:<address> …
    exit=2

    $ … the same environment, with the address the step now passes
        bash bin/agents/reply-to.sh resolve --reply-to arm:<machine>
    arm:<machine>
    exit=0

## The change

`bin/forge/rework-spawn.sh` now names the address itself and passes it on the spawn call: `--reply-to arm:<machine>`
(this machine's arm holder — the wake queue the house law gives a worker's report, and the address `sender.sh`
already resolves the same errand to). `YMIR_REWORK_REPLY_TO` overrides it, so a seat that would rather answer on the
pull request sets `issue:<owner>/<repo>#<n>`; an address that names no road is refused with exit 2 before anything is
read. The dry run prints the address as its own column, so the plan shows it.

## The real road, driven on the brief this step writes

A temp home (`YMIR_HOME` with `hodd/data`, `state/`, `config/`), a `git clone --shared` of the repository as the
project, and a `gh` stub on `PATH` that answers one pull request at a judged head. Nothing is seated: the spawn is
driven with `--dry-run`, which resolves everything and creates nothing. The machine's own name and the checkout path
are elided here — this repository is public.

    $ bin/forge/rework-spawn.sh 998 --repo owner/repo --dry-run
    rework-spawn[1]{pr,head,attempts,report,brief,reply_to,would_seat}
      "998","36a33170e3c6","1/3","$T/home/state/eindri-reports/pr-owner--repo-998-review.md",
        "$T/home/hodd/data/rework-998-36a3317/brief.md","arm:<machine>",
        "<checkout>/bin/agents/einherjar-spawn.sh rework-998-36a3317 $T/proj --mode local-only --harness pi --effort high --reply-to arm:<machine>"
    exit=0

    $ bin/agents/einherjar-spawn.sh rework-998-36a3317 $T/proj --mode local-only --harness pi --effort high \
        --reply-to arm:<machine> --dry-run
    warning: no allow-list at $T/home/config/models-allowed.yaml; the harness default is served
    preflight[1]{engine,isolation,isolation_reason,backend,backend_why,harness,harness_prov,model,model_prov,worktree,brief,mode,yolo,worth,lock}:
      "docker","off","no Isolation: line in the brief — herdr is the ordinary road","herdr","the herdr server answers (pgrep/API) — herdr is the fleet backend; tmux is only the fallback","pi","","<harness default>","none — the harness default is served","$T/proj/.yggdrasil/rework-998-36a3317","$T/home/hodd/data/rework-998-36a3317/brief.md","local-only","off","yes","no"
      launch: cd $T/proj/.yggdrasil/rework-998-36a3317 && pi --prompt "$(cat $T/home/hodd/data/rework-998-36a3317/brief.md)"
      sender: agent the arm holder · arm <machine> · <machine>
      dispatch_profile: <none active — the machine resolution governs>
    exit=0

Two readings matter in that output. `worth` is **yes**, so the brief this step writes passes the spawn's own
worth-a-smith judgement — the `# Task` and the delivery contract are accepted by the real door, not by a stub that
mimics it. And `sender: agent the arm holder · arm <machine>` is the spawn's own reading of the address this step now
passes: the worker's report is addressed to a wake queue.

## Proof of the fixed call

`bin/forge/tests/test_rework_spawn.sh` 26 passed, 0 failed (it was 22 before this rework; the four new assertions are
the address on the spawn call, a named address passed through, an address that names no road refused, and the same
refusal seating nothing). The stub now logs its whole command line, so the assertion is about the call the road
receives rather than about the door's internal variables. With `--reply-to "$REPLY_TO"` removed from the real spawn
call, two of those assertions fail (`the spawn call carries --reply-to arm:<machine>`, `a named address is passed
through`) — the test pins the fix. Gate row `9220-rework-spawn`; `bin/forge/tests/test_judge_merge.sh` 79/0 unchanged.
