# Grein homes — give each domain its own folder, charter and tools

## What it is

A harness reads the folder it starts in as its home. A **Grein** is one of the eight domains (Brokk Forge, Utgard
Studios and the rest). This door lays out a home for one of them, so that an agent started there reads that domain's
charter, skills and tools.

The home has two halves. The folder you name holds what can be shared. Its `memory`, `state` and `inbox` are links
into your private home, at `$YMIR_HOME/greinar/<grein>/`, and its `.gitignore` keeps them out.

This lays out folders only. It starts no agent and gives no agent new rights.

## What you need

- A private home (`$YMIR_HOME`).
- `python3`.

## Do it

List the domains:

```bash
python3 bin/vault/grein-home.py list
```

See what would be made, then make it:

```bash
python3 bin/vault/grein-home.py seed utgard --home <folder>
python3 bin/vault/grein-home.py seed utgard --home <folder> --apply
```

Fill in `AGENTS.md` in that folder, delete each `(unfilled)` mark, then check:

```bash
python3 bin/vault/grein-home.py check utgard --home <folder>
```

## If it does not work

| Line | Meaning |
|---|---|
| `missing` | run `seed --apply`; it adds only what is not there |
| `not-private` | a real folder stands where the link belongs; move its content into the private half yourself |
| `not-ignored` | your own `.gitignore` would publish that folder; add the line |
| `unfilled` | the charter still has `(unfilled)` marks |

## CHANGE LOG

- **2026-11-28** — written with the door (plan 383, the layout only).
