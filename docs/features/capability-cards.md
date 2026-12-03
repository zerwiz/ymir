# Find before you forge: capability cards

## What it is

A card is a few comment lines inside a script that say what it does and **when** to use it. One search reads every
card, so an agent or a person finds the tool that already exists before writing a new one.

## What you need

- `python3`.
- Nothing else for Ymir's own cards. For private tools, list their folders in your home's `config/card-roots`.

## The commands

```sh
bin/gates/capabilities.sh find "tell the other machine"    # search by what you are about to do
bin/gates/capabilities.sh cards                            # every card
bin/gates/capabilities.sh before-write bin/x/new-tool.sh   # what a new script would duplicate
bin/gates/capabilities.sh audit                            # doors with no card, cards with no test, overlaps
bin/gates/capabilities.sh --check                          # refuse a malformed card (runs in the gates)
```

In any harness with the Ymir MCP, the tool is `ymir_capability`. In Claude Code, writing a new script under `bin/`,
`tools/` or `scripts/` shows the closest cards by itself.

## Writing a card

Put the block after the script's header comment:

```sh
# card:
#   id: render-clips
#   does: render clips from stills
#   when: render the clips; make video from stills
#   run: tools/clips.sh <shots>
#   effect: gpu, write
#   test: tools/tests/test_clips.sh
# end card
```

`effect` is one or more of `read`, `write`, `network`, `gpu`, `operator`. Words in `when` are separated by `;` and
count most in the search.

## Limits

- Only carded scripts are found. The audit says how many have no card yet.
- The search matches words, not meaning.
- A new script without a card is reported, not refused.
- The automatic look before a write exists in Claude Code. Other harnesses use the command or the MCP tool.
- A card is not turned into its own MCP tool, and nothing runs a card's command for you.

## If it does not work

- `no card matches`: use other words, then look in `bin/INDEX.md` and the folder indexes.
- A home card is missing: check the folder line in `config/card-roots` and run `cards`.
- The Claude look is silent: run `bin/seat/harness-extensions-install.sh` to seat the hook.

## CHANGE LOG

- 2026-11-28 — opened with plan 385.

## 2026-12-03 — more doors carry cards, and a new door without one is named (plan 385)

Fifteen more doors carry a card: the mail connector, the Google Doc reader and its engine, the notify door, the plan
ledger, the voice door, the PR opener, the judge's merge door, the errand watchers, the seat sweep, the script scan,
the loud-stop helper, the mutation run, and the two new wards.

`bin/gates/guards/card-guard.sh` runs with the other tree wards. It names every script a branch adds under `bin/`
without a `# card:` block. It is report-only and refuses nothing until `YMIR_CARD_GUARD=enforce` is set.
