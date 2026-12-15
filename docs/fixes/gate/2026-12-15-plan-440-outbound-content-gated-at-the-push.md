# Outbound content is gated at the push (plan 440 item 2)

`branch-guard.sh` now judges every outgoing range, not only protected destinations. For each pushed ref it
reads the diff it sends and refuses:

- a commit author or committer mailbox that is not a noreply account or a house identity (`identity-guard.sh
  --range <base> <head>`);
- a signing keystore asset (`*.jks`, `*.keystore`, `*.p12`, `*.pfx`, `keystore.properties`, `release.keystore`)
  or a keystore password/alias line added to the diff;
- a word or host on the operator's deny list over the added lines (`public-guard.py --added <base> … --strict-names`).

The gate pack now seats `branch-guard.sh` and its pre-push hook runs the same outbound check in every repository
the fleet pushes to, public or private (P-0124, P-0142, P-0161).

A new ward, `add-all-guard.sh`, refuses a bare `git add -A`/`-a` in a non-test `bin/` script; the one existing
script in a scratch repository (`sessrumnir-sync.sh`) now names its pathspec. Test:
`bin/gates/tests/test_branch_guard_outbound.sh` and `bin/gates/tests/test_add_all_guard.sh`; both run in
`bin/gates/checks.d/9355-plan-440-outbound.sh`.
