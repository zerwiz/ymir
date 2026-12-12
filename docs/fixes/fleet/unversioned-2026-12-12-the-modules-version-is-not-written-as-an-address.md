## fleet · unversioned · 2026-12-12 — the module's version is not written as an address

### Why

CI's `PR identity ward` refused the head of this pull request, and the refusal was one character wide in effect: the
body wrote the module and its pinned version as `@a2a-js/sdk@1.3.0`, and the ward reads `something@1.3.0` as a
mailbox, because `1.3.0` is a dot-separated domain. It is not an address — it is a version — but the ward cannot tell,
and the body is public the moment it is opened (RULES/04).

Nothing in the branch was at fault: `tools/tickets-mcp/package.json` and its lockfile declare the module, `fleet-ensure.sh`
reinstalls when any declared dependency is missing, and the `fleet-doors-deps` gate fails an undeclared import.

### What changed

- The pull request body names the module in prose and its version without an `@`: "the a2a-js sdk pinned at 1.3.0".
  The bare module path in the code spans is unchanged.
- No file in the branch changed. `bin/gates/guards/pr-identity-guard.sh` on the repository: `pr-identity-guard: OK`.

### Test

`bash bin/gates/guards/pr-identity-guard.sh 1098` — a local judgement of the same title and body the CI ward reads.

**Why a new head:** a pull request's checks answer to its head sha, and the ward's failure on the old sha stays in the
rollup next to the new success. The seal road reads every row of that rollup. This commit gives the clean body a head
whose checks are only its own.

### Files

- `docs/fixes/fleet/unversioned-2026-12-12-the-modules-version-is-not-written-as-an-address.md`
