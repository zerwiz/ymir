# The mocks scan reads the bin index's legend as vocabulary

**Component:** gates · `.agents/skills/galdr-ymirsystem/scripts/mocks-scan.sh`

## What was wrong

The commit hook regenerates `bin/README.md`, and the regenerated page now carries the legend of the register's states,
including `forward` = "a stub to the new home". The mocks scan read that phrase as a half-built door, so any pull
request whose commit regenerated the page went red on the whole-tree gate (seen on #986). The scan already excused
the same phrase in `bin/gates/inventory.sh`, which writes the page, but not in the page itself.

## What changed

One more excuse line: `bin/README.md`, matched on the phrase "a stub to the new home" only. A stub anywhere else, or
any other wording in that page, is still caught.

## Proof

With #986's regenerated `bin/README.md` in the tree, `mocks-scan.sh .` exits 1 without this line and 0 with it.
