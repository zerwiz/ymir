## gates · unversioned · 2026-12-10 — a seat may push its own branch and open its pull request

The agent audit counted 294 harness refusals in 1,072 tool errors, 68 of them on push, pull request or merge.
The Claude seat profiles refused by matching text over the whole command line. `git push -u origin eindri/x; gh pr
create --base main` was refused because the line held `git push` and, later, ` main`. A pull request body that
said "merge that first" was refused as a merge.

### What changed

- `.agents/harnesses/claude-worker.settings.json` and `claude-judge.settings.json`: the six whole-line rules for
  `git push … main|master` and `gh … pr … merge` are gone. A `PreToolUse` hook replaces them.
- New `src/ymir_runtime/push_guard.py` reads the command as a shell would, one simple command at a time. It
  refuses a push whose destination is `main` or `master`, `--all`, `--mirror`, and `gh pr merge`. Text in a
  commit message, a body or a here-document is not a command.
- `src/ymir_runtime/claude_seat.py` points the hook at the engine's own copy when it writes a seat's profile.
- The other deny rules are unchanged. A missing guard file allows the command; the repository's own ward and the
  branch protection still stand.

### Not changed

Refusals from the harness's automatic permission classifier come from sessions in auto mode, not from these
profiles. A `local-only` errand is not newly refused a push.

### Proof

`cd src && python3 -m unittest ymir_runtime.tests.test_push_guard` replays refused commands of the shapes found in
the audit's evidence: the old rules match them, the seat now allows them, and a push to `main` is still refused.

## CHANGE LOG

- 2026-12-10 — written with the errand that built the figures the agent audits called for.
