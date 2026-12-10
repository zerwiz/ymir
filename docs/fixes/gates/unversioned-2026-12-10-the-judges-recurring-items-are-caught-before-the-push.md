## gates · unversioned · 2026-12-10 — the judge's recurring items are caught before the push

About two thirds of some thirty rework items on 2026-12-10 were the same few mechanical faults. Each was found by a
judge after a push, a CI run and a review, and each cost a whole round:

- a model id or provider passed as a default in code (RULES/07-A): #1028, three rounds;
- a new four-digit port (RULES/07-C): #1029;
- an appended, dated section, or a section after the CHANGE LOG (RULES/06): #1025 and #1029, twice each;
- a stale capability register: #1029, #1031, #1033.

The `config` gate in `compliance-check.sh` reads shell, JSON and YAML only. So a Python or TypeScript default
(`os.environ.get("X", "provider/model")`) slipped past it, and widening it would turn main red on old debt.

### What changed

- `bin/gates/guards/lessons-guard.sh` (new) judges ONLY THE LINES A BRANCH ADDS, against the merge base, for those four
  faults.
  - A port already named on the base is existing, and left alone (RULES/07-C).
  - Old dated sections in a touched file are printed as notes; only new ones fail.
  - Waivers are written on the line (`allow-model-literal:`, `allow-port:`).
  - Tests, templates, `RULES/` and `docs/contract-history/` are exempt.
  - `--head <ref>` judges another ref, so a judge seated on a worktree of main can run it.
- `bin/gates/guards.sh` runs it in both postures (the pre-push diff and CI).
- Gate `9300-lessons` runs its test.

### Proof

`bin/gates/tests/test_lessons_guard.sh`: 12 cases pass. Against the real heads of 2026-12-10:

- #1028 `bbaa39544`: the two fallback models are refused, as the judge asked.
- #1029 `de102a9c1`: port 8325 is refused.
- #1025 `aa1ec5352`: the section after the CHANGE LOG is refused.
- The approved heads of #1021, #1025, #1029, #1030, #1033, #1035 and #1036 are clean.
- On #1023 it found sections added after a CHANGE LOG that the judge had missed.

## CHANGE LOG

- 2026-12-10 — forseti (the heart's PR loop), for the operator. Source: the operator, 2026-12-10, "why don't we have
  learned how to merge and fix the issues accurately", then "Fix all problems".
