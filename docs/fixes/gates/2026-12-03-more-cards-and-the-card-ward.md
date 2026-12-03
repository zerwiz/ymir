# Gates: fifteen more capability cards, and a ward that names a new door without one

**Plan 385, the next steps after the first cards. Built 2026-12-03.**

## Why

A door without a card cannot be found by intent (`capabilities.sh find`), so an agent writes it again. Twenty-three
doors carried cards. Nothing named a new door that arrived without one.

## What changed

- Cards on `bin/mail/connect.sh`, `bin/mail/gdoc.sh`, `bin/mail/gna_gdoc.py`, `bin/notify/send.sh`,
  `bin/records/plan.sh`, `bin/voice/voice-door.sh`, `bin/forge/pr-open.sh`, `bin/forge/judge-merge.sh`,
  `bin/agents/eindri-watch.sh`, `bin/seat/seat-reap.sh`, `bin/gates/script-audit.py`, `bin/gates/loud-stop.sh`,
  `bin/gates/mutation-run.sh`, and the two new wards.
- `bin/gates/guards/card-guard.sh` (new, in `bin/gates/guards.sh`'s one list): names every script a branch adds under
  `bin/` (committed, staged or untracked) with no card. It is report-only, and `--enforce` or
  `YMIR_CARD_GUARD=enforce` refuses.
- `bin/gates/loud-stop.sh` answers `--help` and refuses to be run instead of sourced.

## Proven

`bin/gates/capabilities.sh find "read a google doc"` answers `google-doc-read` first. Every carded door still answers
`--help` (`bin/gates/help-line.py --state`). `card-guard.sh` is clean on this branch.

## Waits

The studio's tool cards, the home's `config/card-roots`, the most-used 100 (§7.2), house `TOOLS.md` files, and the
pre-write look in the other harnesses.
