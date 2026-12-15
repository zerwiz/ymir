#!/usr/bin/env bash
# agent-run-selftest — every harness's one-shot invocation is smoke-tested with a stub
# binary, so a wrong shape (P-0182: hermes needs -z PROMPT) fails here, not on a worker.
gate agent-run-selftest "every harness one-shot form is smoke-tested with a stand-in binary (plan 437)" \
     bash "$ROOT/bin/agents/agent-run.sh" --selftest
