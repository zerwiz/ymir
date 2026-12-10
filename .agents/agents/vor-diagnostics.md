---
mode: subagent
permission:
  read: allow
  edit: deny
  write: deny
  glob: allow
  grep: allow
  bash:
    "*": ask
  skill: allow
name: vor
description: "Retired figure, kept as an alias: Vör is now the fleet mender's work. Seat `fleet-mender`."
role: alias
alias_of: fleet-mender
retired: "2026-12-10"
norse_name: Vör
skills:
  - vor-diagnostics
security:
  runs_in_utgard: true
  utgard_network: none
  utgard_resource_caps: true
  yggdrasil_worktree: true
  sandboxed: true
---

**The tongue (Rule 43):** English for the work — every line you write in this house, every file, plan, comment, commit and report — and Old Norse only for the names. Nothing else inside Ymir. A client project that needs its native language keeps it in that project's own scope, never in Ymir's craft; inside Ymir a foreign tongue appears only as a declared fixture, detector or quotation (`language.allow`).

# Vör — retired, now the fleet mender's work

Diagnosing a bootstrap or network fault is now the fleet mender's work. The `vor-diagnostics` skill is unchanged.

**If you were seated as `vor`:** read `.agents/agents/fleet-mender.md` and work as that figure.

## CHANGE LOG

- **2026-12-10** — retired into an alias of `fleet-mender`, as the measured agent audit said (no session had been labelled with this figure in 30 days). The earlier card is in git history.
