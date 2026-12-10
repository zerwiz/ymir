#!/usr/bin/env bash
# canary — the end-to-end canary's ExUnit suite (plan 392). It runs where Elixir is installed and
# prints SKIP elsewhere, because the canary is only raised on a seat that has Elixir.
gate canary "the canary's own tests pass where Elixir is installed (plan 392)" \
     bash "$ROOT/.agents/tests/canary.test.sh"
