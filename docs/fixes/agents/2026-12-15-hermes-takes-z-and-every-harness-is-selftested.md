## agents · unversioned · 2026-12-15 — hermes takes -z, and every harness one-shot form is smoke-tested

### Why
`bin/agents/agent-run.sh` passed the task to Hermes as a bare argument; the CLI reads its first
argument as a subcommand and wants `hermes -z PROMPT`, so no Hermes worker ever started through
that road (P-0182). The one-shot form now lives in one `one_shot()` function, Hermes takes `-z`,
and `agent-run.sh --selftest` runs every harness's one-shot form against a no-op prompt with a
stub binary in a gate.

### Files
- `bin/agents/agent-run.sh`
- `bin/gates/checks.d/0336-agent-run-selftest.sh`

### Test
`bash bin/agents/agent-run.sh --selftest`
