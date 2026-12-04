# Gates: a capability card sits below its door's own description

**Plan 385, a repair in the same change. 2026-12-03.**

## Why

The new cards were placed on line 2 of each door. The bin indexes read a script's first comment line as what it does,
so fifteen doors were listed as doing "card:", and fixed-range `--help` texts printed the card.

## What changed

The cards in the doors carded today move below each door's own description line. Every `--help` that prints a fixed
range of the header now skips the card block. The tracked `bin/*/INDEX.md` files are rewoven.

## Proven

Each touched script parses and answers `--help` (`bin/gates/help-line.py --state`). `test_capability_cards.sh` and
`test_script_audit.sh` pass. `bin/mail/INDEX.md` lists `connect.sh` by its description again.
