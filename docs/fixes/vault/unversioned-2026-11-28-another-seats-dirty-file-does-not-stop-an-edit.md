## vault · unversioned · 2026-11-28 — another seat's dirty file does not stop an edit of the home

`home-sync.sh begin` failed whenever an uncommitted file of another agent overlapped what origin had. Two more
faults sat beside it: `ship` committed the whole index, so another agent's staged file went out under this
message, and a failed merge was always aborted, including a merge another agent had open.

### What changed

- `bin/vault/home-sync.sh`
  - `begin` names the files in the way, says the tree is behind, and exits 0. It never stashes or edits them.
  - `ship` commits the named paths only.
  - When this tree cannot merge, `ship` merges and pushes from a temporary worktree of origin, then removes it.
  - A merge that is already open is refused with exit 3 and left open.
  - A real conflict is still refused with exit 3.

### Proof

`bash bin/vault/tests/test_home_sync_dirty_tree.sh` and `bash bin/vault/tests/test_home_redaction_filter.sh`.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
