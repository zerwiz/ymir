## gates · unversioned · 2026-11-28 — every bin script answers --help, and the index says its state

Many entry scripts did not read `--help`, so asking one for help ran its work. The index had no state column, and
its "a door with no header" finding could never fire: a script with no comment was described by its first line of
code.

### What changed

- `bin/gates/help-line.py` (new) — finds entry scripts with no `--help`, and adds a one-line answer that runs
  before anything else. The answer is taken from the script's own header.
- The answer was added to the scripts that lacked it. Libraries, tests, gate fragments, the vendored `fm-*`
  runtime and the collaboration kit are not judged. The rest are named with a reason in
  `bin/gates/registers/help-exempt.tsv`.
- `bin/gates/inventory.sh` — two new columns, `state` and `help`. `--check` now refuses a script that does not
  parse and a script with no header. Known unparsed scripts are named in `bin/gates/registers/broken-known.tsv`.
- `bin/gates/checks.d/0570-bin-help.sh` — the gate.

### Proof

`bash bin/gates/tests/test_bin_help_and_state.sh`.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
