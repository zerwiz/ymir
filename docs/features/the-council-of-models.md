# The council of models

> **Status:** shipped 2026-10-20 as the first slice (plan 92). Two to five models sit on one
> question, debate it, and hand down one verdict. It writes nothing — recording is yours.

## What it is

A **council**: several different models, each with its own remit, answering one question; then a
debate round where each seat reads the others and may change its mind; then an arbiter that merges
the answers into one decision **and keeps the disagreements visible**.

Lögrétta was the law council of the Althing — the assembly that hears a case, argues it, and hands
down one judgement. This is that council, for models.

## What you need

- **pi** on `PATH` (the seats are clean-room `pi` children — that is how two seats are two models).
- **A stack file** at `$YMIR_HOME/config/logretta-stack.yaml`. **The installer and every
  update seed it for you** (`step_council` → `bin/pi/logretta-ensure.sh`), copying the
  template only when the home has none — an existing stack is never overwritten. To seat or
  repair it by hand:

  ```sh
  bin/pi/logretta-ensure.sh status     # seated? valid?
  bin/pi/logretta-ensure.sh ensure     # seed from the template if absent
  ```

  Two to five slots; each slot is a `name`, a `model` (a fully-qualified `provider/id` exactly as
  pi serves it), a `lens`, and a `rail` (`local` · `fleet` · `hosted`).
- Models that pi can actually reach. `bin/seat/valknut-load.sh --check` proves the extension is
  deployed; `logretta_stack` (the tool) proves the stack is valid.

## The commands

Inside a pi session:

| tool | what it does |
|---|---|
| `logretta_stack` | validate the roster, print it, and print the honest queue |
| `logretta_sit` | sit a council on one question: `{ topic, recall?, rounds? }` |

From a shell, the same thing without a session:

```sh
LOGRETTA_STACK=~/.cache/logretta/stack-live.yaml node -e '
const {default:make}=await import("./.pi/extensions/logretta/index.ts");
const tools=new Map(); make({registerTool:t=>tools.set(t.name,t)});
console.log((await tools.get("logretta_sit").execute("1",{topic:"your question"},null,null,{cwd:process.cwd()})).content[0].text);
'
```

## The council you can watch

```sh
bin/pi/logretta-council.sh divide --room the-elders --task "your task"   # the chair gives each seat a slice
bin/pi/logretta-council.sh sortie --room the-elders --task "your task"   # every seat on the same quest at once
```

Each seat gets its own pane in the herdr workspace `council-sitting`, where you see each file it opens and each word it
says. A seat can read and search the tree, and nothing else. The stack sets how long a seat may work
(`timeout_seconds`) and how much one sitting may bring back (`max_total_chars`). `COUNCIL_PANES=off` runs the seats in
your own shell. `bin/pi/logretta-panes.sh down` closes the panes.

The chair draws on a budget of its own, of the same size, so a verdict is never refused because the seats spent the
sitting's allowance first. If the chair returns nothing at all, the run is refused rather than reported as done: a line
goes into the room saying the council has not ruled, nothing is written to the well, and the command exits 5.

## A seat on the Claude Code CLI

A stack row may name its harness. With no `harness` the seat runs on pi, as before.

```yaml
  - name: mimir
    model: anthropic/claude-sonnet-5-5   # fable | opus | sonnet | haiku | claude-*, with or without anthropic/
    lens: architect
    rail: hosted
    harness: claude                      # pi (default) | claude
```

A claude seat takes an Anthropic model only. Any other id is refused before a pane is raised.

Raise a mixed council with `bin/pi/logretta-panes.sh up --room <room>`. Close it with `down`.

- The claude seat gets `Read`, `Grep` and `Glob`. It loads no contract file, hook, setting or MCP server of the
  project or the user. It carries its figure's persona and a short council charter.
- It hears the room as a pi seat does: a line addressed to it, under the room's `rate_per_hour`. The line is typed
  into its pane. It must be a member of the room.
- Its final answer to that line is appended to the same room record by Claude Code's `Stop` hook. What a person types
  into the pane is answered in the pane and is not posted.
- It watches the `--room` you named, and hears lines said after it sat down.
- Its files are in `$YMIR_HOME/state/council/seats/<room>.<seat>/`. `tap.log` says what was typed and posted.

`divide` and `sortie` honour `harness: claude` too. `logretta_sit`, `debate` and `report` run every seat on pi. If you
use those, write a claude seat's model in the `anthropic/claude-…` form.

## The lenses

A seat is a **remit**, not just a model. Six ship today, and a custom name gets its own brief:

| lens | judges |
|---|---|
| `architect` | shape, seams, ownership, the expensive-to-reverse decision |
| `security` | the threat model, the door opened, the silent failure |
| `cost` | wall-clock, tokens, VRAM, and the recurring bill |
| `skeptic` | the unstated assumption, the first failure, what would prove it wrong |
| `operator` | the commands, the failure messages, what the human must remember |
| `recon` | what is measured, what is assumed, what must be read first |

Every seat receives the same **charter** (advise don't act; argue from your remit; be concrete;
separate knowledge from assumption; you may refuse) and every round has an **output contract**
(`POSITION / BECAUSE / THE HARD PART / WHAT WOULD CHANGE MY MIND`), so a missing section is
visible instead of hidden in prose.

## Limits — read these

- **Nothing is written.** No file, no code, no plan. The verdict is returned to you; record it with
  `ymir_note`, `ymir_plan`, or a Skuld ticket.
- **A seat in a sitting is read-only and sandboxed by its own flags**: `--tools read,grep,find,ls`,
  `--no-extensions`, `--no-session` on pi, and `--tools Read,Grep,Glob` on claude. No seat in a sitting can write,
  edit, or run a shell command. In the live panes of `logretta-panes.sh up`, a claude seat is read-only; a pi seat
  has pi's ordinary tools.
- **Local seats speak in turn.** On a rail started with `--models-max 1` (heimdall does), only one
  local model is resident, so each local seat waits for the last to unload. Hosted seats run in
  parallel; the queue line says which is which **before** you spend anything.
- **A budget line per sitting** (`max_total_chars`) stops the council loudly rather than quietly
  spending more. `timeout_seconds` is per seat.
- **Vault content must run local-only.** Nothing from the vault may reach a hosted model
  (Rule 15). A stack whose vault runs mix `local` and `hosted` rails is your error, not the tool's.

## If it does not work

| symptom | cause | remedy |
|---|---|---|
| `no stack at …` | no stack file in the home | copy `config/logretta-stack.example.yaml` to `$YMIR_HOME/config/logretta-stack.yaml` |
| `the stack is invalid: unknown key …` | a typo in the stack | the message names the line and the known keys |
| every seat `FAILED: … exit 127` | `pi` not on `PATH` for the child | run from a normal session, or set `LOGRETTA_PI` |
| every seat `FAILED: model not found` | the id is not what the provider serves | ask the rail: `curl $BASE/v1/models` with the key, and copy the exact id |
| one seat `FAILED: timed out` | a local load slower than `timeout_seconds` | raise it for that stack, or seat a smaller model |
| `BUDGET` in the output | `max_total_chars` reached | raise it deliberately, or ask a narrower question |

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-11** — an Eindri (errand council-fix-shim-pi-council), after the council's audit: added *The council you can watch* (seats read, run in panes, obey the stack's limits), and said there what a chair with its own allowance and a chair that says nothing each mean.
- **2026-12-12** — an Eindri (errand sindri-the-council-can-sit-on-t-8fa8788d), on the Allfather's request: added *A seat on the Claude Code CLI*. The read-only limit said "Every seat"; it now says which seats, because a live pi pane has pi's ordinary tools.
