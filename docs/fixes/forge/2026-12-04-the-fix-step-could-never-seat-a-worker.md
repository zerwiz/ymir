# The fix step could never seat a worker

**Date:** 2026-12-04 · **Component:** forge

## What was wrong

`bin/forge/rework-spawn.sh`, as first opened in #998, was proved only with `--dry-run`, which stops before the spawn.
The real road failed every time, for three reasons:

1. **No `# Task` section in the brief.** `einherjar-spawn.sh` judges the errand by the brief's `# Task` text
   (worth-a-smith) and refuses a brief that has none, so every spawn exited 1 and the items waited for a person.
2. **The project was the pin.** `judge-merge` runs from the release folder, so `PROJECT` defaulted to a folder that is
   not a git working tree, and the spawn refuses to cut a worktree from it.
3. **The bound did not bound.** Attempts were counted per head, but every worker's push makes a new head, so a rework
   that never converges would seat a fresh worker on each head forever.

Smaller: the brief was written under a path derived by hand (not the `hoard_data_dir` the spawn reads), the same errand
id was reused for every attempt (the spawn refuses a second seat with a live id), the pull request's metadata went
through one shared scratch file, and the brief told the worker to `git checkout` a branch from inside a worktree that
already sits on a branch of its own.

## The change

- The brief carries `Delivery contract: mode=local-only`, a `# Task` section with the judge's items verbatim, and a
  `# Rules` section; the worker detaches onto `origin/<branch>` and pushes `HEAD:<branch>`.
- `judge-merge` passes `YMIR_REWORK_PROJECT=$(clone_of "$repo")`; `rework-spawn` refuses a project that is not a git
  working tree and says which variable to set.
- At most three workers per **pull request**, across heads; a second call on a head that already has a worker waits.
- The errand id is `rework-<pr>-<head7>`; state and data come from the same `hoard_*_dir` roots as the spawn.
- A missing or non-numeric pull request number is a usage error before anything is read.

## Proof

`bin/forge/tests/test_rework_spawn.sh` mocks `gh` and the spawn road (the stub applies the spawn's own brief checks):
16/0. With `# Task` renamed it fails 8 of 16; with the bound per head again it fails 3 of 16. Gate row
`9220-rework-spawn`.

## Correction (2026-12-04, the rework of #998) — proved on the REAL spawn road, and given a return address

The proof above was a stub's. The judge said so plainly, and the stub could not have caught the second fault, because
a stub is not the door that refuses:

**The real road refused for a fourth reason, and this one stopped the step before it could ever seat anything.**
`einherjar-spawn.sh` resolves a return address before it seats a worker (`reply-to.sh resolve`), and a rework is
reached from a clock — `review-watch` / `judge-merge` under Nornir — where there is no herdr pane, no Hermes session,
no `YMIR_REPLY_TO` and no arm owned by that shell. `reply-to.sh` then refuses with **exit 2**, the spawn exits 2, and
`rework-spawn` printed `the spawn failed (exit 2); the item stays for a person`. Every NEEDS-REWORK on a machine with
no interactive seat went straight back to waiting for a person, which is the hole the step was written to close.

### How it was measured

    $ env -u YMIR_REPLY_TO -u HERMES_SESSION_ID -u HERDR_PANE_ID YMIR_REPLY_TO_ARM_HELD=0 \
        bash bin/agents/reply-to.sh resolve
    refused: this ask carries no return address — pass --reply-to <kind>:<address> …
    exit=2

    $ … same environment, with the address the step now passes
        bash bin/agents/reply-to.sh resolve --reply-to arm:<machine>
    arm:<machine>
    exit=0

### The change

`bin/forge/rework-spawn.sh` now names the address itself and passes it on the spawn call:
`--reply-to arm:<machine>` (this machine's arm holder — the wake queue the house law gives a worker's report, and the
address `sender.sh` already resolves the same errand to). `YMIR_REWORK_REPLY_TO` overrides it, so a seat that would
rather answer on the pull request sets `issue:<owner>/<repo>#<n>`; an address that names no road is refused with exit 2
before anything is read. The dry run prints the address as its own column, so the plan shows it.

### The real road, driven on the brief this step writes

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

### Proof of the fixed call

`bin/forge/tests/test_rework_spawn.sh` 26 passed, 0 failed (it was 22 before this rework; the four new assertions are
the address on the spawn call, a named address passed through, an address that names no road refused, and the same
refusal seating nothing). The stub now logs its whole command line, so the assertion is about the call the road
receives rather than about the door's internal variables. With `--reply-to "$REPLY_TO"` removed from the real spawn
call, two of those assertions fail (`the spawn call carries --reply-to arm:<machine>`, `a named address is passed
through`) — the test pins the fix. Gate row `9220-rework-spawn`; `bin/forge/tests/test_judge_merge.sh` 79/0 unchanged.
