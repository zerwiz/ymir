# The split ledger proves a move from the suite

**2026-12-12.** Plan 408, part A. Valaskjálf left the suite's repository (Gimlé, `apps/valaskjalf`), not Ymir's,
and six of its commits came from a machine's own address, which a public repository must not carry. The ledger
could prove neither: it read only the Ymir it sits in, and it compared raw author addresses.

`bin/apps/split-ledger.py verify` takes two new options:

- `--source PATH`: the repository the app left. Every check reads it instead of Ymir, and the verdict names it.
- `--mailmap FILE`: authors are compared through this map (git's mailmap, `%aE`) on both sides, and the history
  row says a map was used. The map names the old address, so it stays in the home (`config/split/<app>.mailmap`),
  never in a repository. A map that is not a file is refused (exit 2), never ignored.

Without `--mailmap` a re-addressed commit still reads as lost, as before.

**Proof:** `python3 bin/apps/tests/test_split_ledger_source.py` (6 checks), run by the gate row
`bin/gates/checks.d/9323-split-ledger.sh` together with the older `test_split_ledger_paths.py`, which no gate ran.
On the real move: `verify valaskjalf --repo <zerwiz/valaskjalf> --source <Gimlé> --moved docs/fixes/move/moved.tsv
--mailmap $YMIR_HOME/config/split/valaskjalf.mailmap` → files and history pass, 31 commits, nothing lost.

## CHANGE LOG

- **2026-12-12** — written by errand `valaskjalf-light` (heimdall). Source: plan 408 part A.
