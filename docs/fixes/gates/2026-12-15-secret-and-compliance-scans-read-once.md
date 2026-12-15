# Gates: secret-guard and the compliance scans read the tree once (P-0169)

**2026-12-15 — plan 448 / P-0169.** `secret-guard.sh --all` ran `git show | sed | grep` for each of 7,471 tracked
files: ~29,000 processes and 32 s for one guard run. `compliance-check.sh`'s config gate ran `sed | grep | head` per
file (~5,000 processes) and its skill-index gate ran `printf | grep | sort` per line of every asset (~20,000 processes);
one compliance run took 112 s and the hall server paid it repeatedly.

### What changed

- `bin/gates/guards/secret-guard.sh` reads every blob through one `git cat-file --batch` in a single Python pass,
  keeping the same ignore patterns, env-file refusals and regex; `--all` is 2.4 s and 9 processes.
- `.agents/skills/galdr-ymirsystem/scripts/config-scan.py` owns the Rule 07 config scan in one pass, with the same
  model/provider and absolute-path classes and the same `tests/` exemption.
- `.agents/skills/galdr-ymirsystem/scripts/skill-index-scan.py` owns the skill-index and cited-path scan in one pass.
- `compliance-check.sh` calls both scripts; one run is ~7 s (from ~112 s) with identical rows and details.
- `bin/gates/tests/test_compliance_scans.sh` proves the scans still refuse a planted model value, an absolute user path
  and a dead cited skill; the `secret-guard`, `config-scan` and `skill-index-scan` rows of `config/fork-budget.yaml`
  prove the process count does not grow with N.

### Test

`bash bin/gates/tests/test_compliance_scans.sh`; `python3 bin/gates/tests/test_guards_judge_their_repo.py
secret-guard.sh` (0 failures); `bash bin/gates/checks/push-road.test.sh` (10 pass); `bash
.agents/skills/galdr-ymirsystem/scripts/compliance-check.sh --json` exit 0.

### Files

`bin/gates/guards/secret-guard.sh`, `.agents/skills/galdr-ymirsystem/scripts/compliance-check.sh`,
`.agents/skills/galdr-ymirsystem/scripts/config-scan.py`,
`.agents/skills/galdr-ymirsystem/scripts/skill-index-scan.py`,
`bin/gates/tests/test_compliance_scans.sh`, `bin/gates/checks.d/9357-compliance-scans.sh`
