# The helm guard: the wrong road is refused, and the right one is named

## What it is

The helm is the session that holds the arm. It plans, steers and reviews. It does not do the mechanical work by
hand. The helm guard stops it before the command runs, in Claude Code and in pi, and prints the door to use.

A worker (an Eindri) is never stopped by it.

## What it refuses

| The helm tries | Rule | Use instead |
|---|---|---|
| `claude`, `pi`, or `herdr-run.sh run … claude\|pi` | `raw-seat` | `bin/agents/eindri-start.sh "<request>" --project <p> --id <errand>` |
| `yggdrasil.sh create` | `hand-worktree` | the same: the engine creates the worktree |
| writing a new numbered plan file | `hand-plan` | `bin/records/plan.sh new <slug> --title "<title>"` |
| `git push` | `git-push` | send an Eindri to ship the branches |
| `gh pr create` | `gh-pr-create` | send an Eindri to open the pull request |
| `gh pr merge` | `gh-pr-merge` | the reviewer: `bin/forge/ship.sh <pr>` |
| `systemctl --user enable\|edit`, or writing `~/.config/systemd/user` | `hand-unit` | `bin/fleet/fleet-ensure.sh ensure` |
| `tailscale serve` | `hand-serve` | `bin/fleet/fleet-ensure.sh ensure` |
| `ssh … hdr pane send-text` | `remote-typing` | `bin/fleet/fleet-tell.sh <machine> "<text>"` |
| `npm i -g` | `global-npm` | `bin/engine/ymir-install.sh` |

Reading is never refused: `tailscale serve status`, `systemctl --user status`, `claude --version`, editing a plan
that already exists.

## What you need

- **pi:** nothing. The extension `.pi/extensions/helm-guard.ts` loads with the others.
- **Claude Code:** one hook in `~/.claude/settings.json`. This command seats it:

      bash bin/seat/harness-extensions-install.sh

  It runs the guard from the pinned runtime, so it starts working after the next release is flipped.

## How it knows who the helm is

The arm lease (`$YMIR_HOME/state/.arm.lease`), or the arm's role file beside it, names the helm's process in its
`session=` field. The guard compares that with the process of the session asking.

When the lease says `session=none`, no session holds the arm and the guard refuses nothing. To take the helm:

    bash bin/voice/rodd-arm.sh hold

## In an emergency

Put the reason in front of the command:

    YMIR_GUARD_OVERRIDE="the heart is down and this fix cannot wait" git push

The command runs, a warning is shown, and the reason is written to Runes. If Runes cannot be written, the command
is refused.

## Changing the rules

All rules are in one file, `bin/gates/checks/helm-guard.rules.json`. Both harnesses read it. After a change:

    python3 tests/test_helm_guard.py

## Limits

- It guards against habit. It is not a sandbox: a script that runs `git push` inside itself is not seen.
- OpenCode, Codex, Cursor and Hermes are not guarded yet.

## CHANGE LOG

- 2026-12-10 — written with plan 343, when the guard was built.
