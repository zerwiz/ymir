## agents · unversioned-2026-12-14 · 2026-12-14 — a seat clones a project only when it needs it, and drops it only when nothing lives only there

### Why
plan 346.2: clones on demand, shallow or sparse, and eviction that refuses local-only work; a worker sent to a project with no clone gets one

### Files
- `bin/records/projects.sh`
- `bin/records/project_clone.py`
- `bin/agents/project-target.sh`