# The symlinked-shelf follow-up tests bite on the base

**What was wrong.** The first tests added by the follow-up passed on `origin/main` too: `test_home_write_guard.sh`
case 5 inherited a staged `hodd/saves/assistant/...` file from case 3, and the `filter-check` case in
`test_home_sync_tracked_ignored.sh` had no `.gitattributes` filter to fail on.

**What changed.** Case 5 resets the index and stages only `private-hodd/saves/assistant/.../y.md`, and asserts the
refusal names that canonical path. The sync test adds `private-hodd/memory/*.jsonl filter=gna-redact`, asserts
`filter-check hodd/memory/telegram.jsonl` refuses and names `private-hodd/memory/telegram.jsonl`, then seats the
filter and asserts it passes.

**Proof.** Both suites pass on the head and fail (the two named cases) against `origin/main`.
