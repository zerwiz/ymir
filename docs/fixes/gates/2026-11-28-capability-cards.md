# Capability cards: one registry, read by every door, so a tool is found before it is written again

Date: 2026-11-28 · Component: gates (capability register) · Plan 385

## What was wrong

The register listed every script by file, but nothing said *when* to use one. Search covered skills, not scripts, so
logic that already existed was written again.

## What changed

- A **card** is a `# card:` … `# end card` block in the head of a script: `id`, `does`, `when`, `run`, `effect`, and
  optionally `test`, `markers`, `mcp`, `house`, `inputs`, `outputs`, `reason`, `name`
  (`config/capability.schema.json`). The registry is built from the cards on every read and never stored.
- `bin/gates/capabilities.sh` gained `find`, `cards`, `audit` and `before-write` (engine:
  `bin/gates/capability_cards.py`). `--check` now also refuses a malformed card or one naming a file that is not there.
- Twenty core doors carry a card. Help text ranges that would have printed the card were shortened.
- A private shelf joins the same registry: the home's `config/card-roots` names folders, one per line.
- The Ymir MCP has `ymir_capability`, so every harness searches the same registry.
- Claude Code has a `PreToolUse` look on `Write` (`.claude/hooks/find-before-forge.sh`), seated by the harness
  extension installer. It shows the closest cards for a new script and never blocks.
- Each look through a door is counted in `state/capability-usage.jsonl`. The audit only reports.

Proof: `bash bin/gates/tests/test_capability_cards.sh`.

## CHANGE LOG

- 2026-11-28 — opened with plan 385.
