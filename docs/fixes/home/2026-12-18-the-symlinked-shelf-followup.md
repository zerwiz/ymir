# The symlinked shelf follow-up: every path branch, the ward and the tests

**What was wrong (review of merged PR #1302).**
1. `home-sync.sh ship --dry-run` and `filter-check` did not canonicalise `hodd/...` through `hodd -> private-hodd`;
   the dry-run preview showed nothing while a real ship staged `private-hodd/...`.
2. `home-write-guard.sh` matched the retired globs (`hodd/saves/assistant/**`, `hodd/**/*.lock`) only under the
   logical `hodd/` spelling, so canonical `private-hodd/...` paths bypassed the retired-path ward.
3. No test exercised the home-sync symlink path or the logical-policy helpers for append-only, retired and
   hold-reason checks under `private-hodd/...`.

**What changed.** `home-sync.sh` factors one `canon_shelf` / `canon_args` helper used by `ship`, `ship --dry-run`
and `filter-check`. `home-write-guard.sh` maps `private-hodd/` to `hodd/` when looking up the registry (both the
staged and the message check). `tests/core/test_homedoor.py` now covers `is_append_only`, `is_retired_runtime` and
`hold_reason` for `private-hodd/...`; `test_home_sync_tracked_ignored.sh` covers dry-run, ship and filter-check
through a `hodd -> private-hodd` temp home; `test_home_write_guard.sh` proves a retired `private-hodd/...` path is
refused.

**Proof.** Door suite 36 passed; `test_home_write_guard.sh` all ok; `test_home_sync_tracked_ignored.sh` all ok.

**Review 2 (vacuous tests).** The first test versions passed on `origin/main` too: `test_home_write_guard.sh` case 5
inherited a staged `hodd/saves/assistant/...` file from case 3, and the `filter-check` case had no `.gitattributes`
filter to fail on. Case 5 now clears the index and asserts the refusal names the staged `private-hodd/saves/...` path;
the sync test maps `private-hodd/memory/*.jsonl filter=gna-redact` and asserts the unconfigured filter is refused with
the canonical `private-hodd/memory/telegram.jsonl` name, then passes once the filter is seated. Both fail on the base.
