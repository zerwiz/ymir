## records · unversioned · 2026-12-13 — the fleet's project ledger: every copy, claimed, cleaned by the record

### Why
Agents left 42 GB of Rust build output, 86 work folders and stale worktrees on one machine, whose disk reached 92%,
and nobody could say which copies were pushed, merged, in use or safe to delete. The Allfather, 2026-12-13: "We need
a way to handle all our projects for this in Ymir home: a registry that all workers use and keep updated." And: "It
must be in the YAMLs in Ymir home, registered." And: "We work on a lot of projects and a lot of companies."

### What
- `bin/records/project_copies.py` (new), behind `projects.sh scan|claim|release|held|where|copies|disk|page|digest|import|clean`.
  The ledger is YAML: `hodd/identity/project-copies/<machine>.yaml`, one machine-written file per machine; the
  hand-kept settings are `hodd/identity/project-copies.yaml`. Every copy carries its company and realm; an unknown
  company is flagged, a confidential project is kept by id and path only and never archived to an unapproved drive.
- `config/projects.schema.json` gains `$defs.copy`, `$defs.copies_ledger` and `$defs.copies_policy`.
- `projects.sh reap` keeps a worktree the ledger holds as claimed; `projects.sh add` records the new clone.
- `projects.sh list --company C` (`projects_status.py`).
- The session head's landing section prints the ledger's digest when work is unpushed or a disk is under the law.
- `bin/time/nornir-job-project-ledger.sh` (new) and its row in `config/cron.yaml.example`: the daily scan, dry-run
  clean, page and one wake.
- The worker contract: the claim and release rule in `bin/time/saga-head-core.md` (the FIXED CORE) and
  `.agents/assets/agents/eindri-core.md` (the Eindri brief).

### Files
- `bin/records/project_copies.py`, `bin/records/projects.sh`, `bin/records/projects_status.py`
- `config/projects.schema.json`, `config/cron.yaml.example`
- `bin/time/saga-session-start.sh`, `bin/time/nornir-job-project-ledger.sh`, `bin/time/saga-head-core.md`
- `.agents/assets/agents/eindri-core.md`
- `tests/test_project_ledger.sh`
- `docs/features/the-project-ledger.md`, `docs/features/_catalogue/entries/04-122-the-project-ledger.md`

### Verified
`bash tests/test_project_ledger.sh` — fixtures of every kind (pushed, unpushed, dirty, merged worktree, claimed,
scratch, confidential, unknown company, archive): scan, claim, refused second claim, refused release, release,
views, a dry run that changes nothing, `clean --apply` (rescue to a cleanup branch with `.env` held back, deletes,
build clear, verified archive), import of a clean-up manifest, and reap keeping a ledger claim. `bash
tests/test_projects_status.sh` still passes.

## CHANGE LOG

- **2026-12-13** — opened.
