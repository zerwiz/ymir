# Factory errands — send a worker through Smíðja

## What it is

An errand can take one of two roads. A **pane** is a free agent in a herdr pane: versatile, good for exploring,
repairing a live machine, or research. **Smíðja** is controlled: it runs plan → build → test → review → document,
checks each agent's claims with a gate, commits as it goes, and writes every step to a trace. A Smíðja errand is
done only when the trace shows every phase earned it.

## What you need

- Ymir installed (the installer also installs Smíðja; by hand: `bin/apps/apps.sh install smidja`).
- `uv`, `pi`, and a model this machine serves.
- A project with a stamped smithy (`smidja/`). Ymir has one.

## Do it

**Let the brief decide.** A brief with a `# Task` section and a `Done when:` line goes to Smíðja. Anything else goes
to a pane. The command prints which road it took and why.

```bash
bin/agents/eindri-start.sh "$(cat brief.md)" --id add-greeting
```

**Force Smíðja:**

```bash
bin/agents/eindri-start.sh "$(cat brief.md)" --id add-greeting --factory sdlc --model <provider/model>
```

**Force a pane:**

```bash
bin/agents/eindri-start.sh "$(cat brief.md)" --id add-greeting --pane
```

**See the plan without starting anything:** add `--dry-run` and read the `road_choice` row.

**What you are told:** a notification when the run starts and when it ends, for example *"Smiðja run started: add a
--json flag; click opens its phase table"*. Clicking it only opens that page. It starts nothing.

**Watch a run:** the pane shows it live. `smidja phases <smidja_id>` lists the phases.

**Check the result yourself:**

```bash
bin/engine/ymir-engine.sh factory verdict <smidja_id>
```

## A brief that works well

```markdown
# Task

Add a `--json` flag to the status command.
Test command: `python3 -m unittest tests.test_status`

# Delivery contract

- Mode: push-and-PR.
- Done when: `status --json` prints valid JSON and the test covers it.
```

- `Done when:` is what makes the brief testable. The reviewer judges against it.
- `Test command:` is what the test phase runs. Without it, Ymir's compliance check runs.
- With `push-and-PR` (or "open a PR") a green run pushes its branch and opens the pull request. It never merges.
  Without those words the commits stay on the local branch `eindri/<id>`.

## Notes and limits

- Both roads use the same worktree, errand record, status log and report to the sender.
- Smíðja runs `pi` only. Asking for another harness sends the errand to a pane (or refuses, if you forced Smíðja).
- Runs use an **online model**: your `--model`, otherwise `SMIDJA_ONLINE_MODEL` or your home's default model. No
  model is written into a config file; the smithy's own config leaves the model empty and the factory fills it.
  The provider's key is read from the vault (`secrets/platform.env`) at the moment of the run and written nowhere.
  Which variable a provider's key comes from is `$YMIR_HOME/config/vault-keys.yaml` (`provider: VARIABLE`, one a
  line) — the only source of that table. The repository ships the shape at `config/vault-keys.yaml.example`; the
  factory carries no provider default, so a provider the file does not name gets no key handed to its lane, and
  the fix is one line in your own file.
- The local rail (`SMIDJA_LOCAL_MODEL`) is a fallback only, used when no online model is served. The errand's status
  log says which lane the run took. A model you name is never swapped for another.
- Review work, research, and work on an existing pull request always go to a pane.
- A forced `--factory sdlc` refuses on a seat without `uv` or `pi`, before the worktree or the pane is made — the
  same words the automatic choice prints ("`uv` is not on PATH, so the smithy cannot run here").
- Turn the automatic choice off with `YMIR_FACTORY=off`.

## If it does not work

| You see | Do |
|---|---|
| `no model for the smithy on this machine` | pass `--model`, with one `bin/model/catalog.sh` lists |
| `has no stamped smithy` | run `~/.local/share/ymir-apps/smidja/current/scripts/install.py` from the project root |
| `did not earn success: …` | read the named phase: `smidja gates <smidja_id>`; continue with `smidja resume <smidja_id>` |
| `no helm, no errand` | seat an arm first; every errand needs someone to report to |

## CHANGE LOG

- **2026-12-10** — written with the feature. Re-stated the same day with the rework of pull request #1028: no model
  is written into a config file (the factory fills it), the provider-to-variable table is the operator's
  `$YMIR_HOME/config/vault-keys.yaml` and nothing else (the shipped `config/vault-keys.yaml.example` documents the
  shape), and a forced `--factory sdlc` refuses a seat without `uv` or `pi`. Source: the judge's items 5 and 7.
- **2026-12-10** — second rework: the vault-key table has no default provider in code any more (`VAULT_KEYS_DEFAULT`
  is gone); `vault_keys(env)` reads the operator's file, or returns an empty table. Source: the judge's items at
  head `713fedfb`:
- **2026-12-11** — council fix-first 10: paths corrected to where the files are now.
