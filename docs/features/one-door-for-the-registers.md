# One door for every generated register

**What it is.** Ymir keeps registers that *describe the tree* rather than being written by hand — the `bin/`
inventory (`bin/README.md`, with `.agents/backend/README.md` beside it) and the capability register
(`.agents/assets/agents/capabilities.md`). Each is written by its own generator, and a change that adds a door
must run **every** generator, not the one it happens to remember. `bin/gates/registers.sh` is the list.

**What you need.** Nothing. It is a shell door over the generators that already exist.

**The commands.**

```
bin/gates/registers.sh list       # every generator, in order
bin/gates/registers.sh generate   # run them all locally; the output is built, never committed
bin/gates/registers.sh check      # judge the SOURCES (0 yes, 1 no)
```

The ward `bin/gates/guards/registers-guard.sh` calls `check`, and it is seated in `bin/gates/guards.sh`, so a
push and CI judge the same set. `--version` and `--help` are there too.

**Generated registers are built, never committed by a PR.** The registers left git (plan 443): `FEATURES.md`,
`bin/README.md`, `bin/INDEX.md`, `bin/<folder>/INDEX.md`, `.agents/backend/README.md`,
`.agents/assets/agents/capabilities.md` and its fragments are ignored by git and built at release. The pre-commit
guard unstages a generated file if it was staged by hand, and CI checks the sources rather than a committed copy.
The order that works is:

```
write → git add the source files → bin/gates/registers.sh generate (local copy only) → commit → push
```

CI and `bin/engine/release.sh build` run the generators themselves, so a fresh clone and a release both carry a
current register without any branch rewriting it.

**Limits, stated plainly.** `generate` writes the registers and nothing else; it never touches code, never
commits and never pushes. `check` reads only. A generator that fails is reported by name and the door exits
non-zero — it does not silently skip one. The list lives in the door and nowhere else: a new generator is added
there, or it is not run anywhere.

**If it does not work.**

- *A gate reports a source finding.* Fix the tracked source it names — a door with no header, a script that
  does not parse, a door the register cannot see — then run `generate` locally to check.
- *`failed <generator>`.* That generator's own error is above the line; run it directly to see why.
- *`unavailable: no generators are declared`.* The list in the door is empty — a door with no generators is a
  pass that proves nothing, so it refuses instead.
- *A generated file was staged by hand.* The pre-commit guard unstages it and names it; commit the source change
  instead, never the generated copy.

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-12-15** — generated registers are built at release and never committed by a PR (plan 443): the old "stage the registers then commit" order and the stale-copy remedy were removed, and the source-check behaviour is stated. Source: plan 443.
