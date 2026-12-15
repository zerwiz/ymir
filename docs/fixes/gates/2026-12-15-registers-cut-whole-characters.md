# Generated registers cut whole characters, not bytes

**What was wrong.** `bin/gates/capabilities.sh` shortened each door's job line with `cut -c1-72`, which cuts
bytes in the C locale. A `§` cut in half left a lone `0xc2` in `capabilities/gates.md`, so the register was
not UTF-8 and `lessons-guard.sh` crashed reading it. `bin/agents/skill-index.sh` cut skill descriptions the
same way.

**The repair.** Both cut through a small Python slice on decoded text. The registers are regenerated and every
tracked markdown file passes `iconv -f utf-8 -t utf-8`.

**Test.** `bin/gates/capabilities.sh --check` and the `iconv` pass over the registers.

## CHANGE LOG

- **2026-12-15** — Eindri (rework-1290): written with the change, on the judge's item 6 for pull request 1290.
