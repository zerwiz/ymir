## canary · 20261210165057 — the hourly beat

### Why

The end-to-end canary (plan 392) sends one small change down the real delivery road, so a broken
review or merge is seen within the hour. It lands on `canary/base`, never on main.

### Files

- `.canary/4efdac93/20261210165057.txt` — this run's beat file, the canary nonce.

### What this run removed

Nothing. `canary/base` held no earlier beat under `.canary/` and no earlier note under
`docs/fixes/canary/` (`git ls-tree -r --name-only origin/canary/base -- .canary docs/fixes/canary`
prints nothing), so there were no previous files to remove.

### Why the note's name starts with `unversioned-`

The fixes guard reads a note at `docs/fixes/<component>/<version>-<slug>.md`, where a version is a
digit-first string or the literal `unversioned`. The previous name,
`beat-4efdac93-20261210165057.md`, matched neither, so the guard refused the push ("refused — no fix
note in this range") and closed canary PR #1032 on that same defect. Naming the note with
`unversioned-` first is the form the guard can see.
