# 12 — `bin/` has a shape: one folder per system, and nothing loose

> Adopted 2026-10-03, after an attempted restructure silently collapsed the capability register
> from 437 door rows to 2.

## The law

1. **Every door lives under a system folder.** `bin/<system>/<verb>.sh` — never `bin/<verb>.sh`
   for anything new.
2. **`bin/` root is an ENGINE, not a drawer.** Only these may sit loose, because they are what
   boots and supervises everything else:
   `ymir-engine.sh · ymir-install.sh · ymir-start.sh · ymir-stop.sh · verify-seat.sh · (and the
   two runtime entry points the engine itself calls)`.
   That list is **short on purpose** — if it grows, the structure is failing.
3. **A door that moves keeps its name and its behaviour.** A move is a relocation, never a
   rewrite. Every caller is repointed in the same commit as the move.
4. **A door may never resolve the repo by counting `..`.** Root is found by walking UP to the
   marker (`.pi/` + `RULES/`), because depth must not be able to blind the index.
5. **The register and the inventory must see every door at every depth**, and their `--check` is
   the proof — not an assertion that the move was tidy.

## Why, in one sentence

**398 doors in one directory is not a library, it is a drawer nobody can open** — and the cost is
not tidiness, it is that no one can tell which file does what without opening all 398.

## The failure this rule exists to prevent

An attempted move (`bin/gates/capabilities.sh` → `bin/gates/capabilities.sh`) rendered a register with
**2 rows instead of 437**. Cause: `ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"` — one
level up from the script. Nested, it resolved `ROOT` to `bin/`, then searched for `bin/*.sh`
*inside* `bin/`, found nothing, and reported a healthy-looking empty index.

> **A generator that resolves its own location by depth can be blinded by a folder.**
> Fix the resolver *first*; move second. Anything else is a coin toss with a 437-row index.

## Enforcement

- `bin/bin-shape-check.sh` <!-- stale-ok: the check moved under bin/gates/checks/ --> fails when a **new** door appears loose in `bin/`, or when a system
  folder contains no door.
- The capability register's `--check` fails if the door count drops **without** the change being a
  recorded move — a silent collapse can never again look like a clean run.

## Help, exit codes and headers

1. **`--help` does nothing but answer.** Every entry script under `bin/` answers `--help` before it reads state,
   writes or sends. `bin/gates/help-line.py --check` is the gate; its exemptions carry a reason in
   `bin/gates/registers/help-exempt.tsv`.
2. **Exit codes:** `0` done · `1` failed, or a finding · `2` wrong usage. A new script uses these. A script that
   needs a further code names it in its header; the codes callers already read are not changed under them.
3. **Every script has a header** that says what it is for. The index reads it (`bin/gates/inventory.sh --check`).

## CHANGE LOG

- **2026-11-12** — this document gained a CHANGE LOG section so it carries its history (RULES/06). Its earlier history is its git log; entries are appended below, never rewritten.
- **2026-11-28** — added: help, exit codes and headers.
- **2026-12-06** — the counsellor seat, at the Allfather's word (RULES/06 rewritten): the 2026-11-28 appended section
  was folded into the body as *Help, exit codes and headers*, and the *Append-only* section ("Corrections are new
  entries here citing the old one. This rule is not rewritten in place.") was removed: this rule is now edited in
  place, with its history in this log.
