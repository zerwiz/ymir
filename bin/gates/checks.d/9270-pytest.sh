#!/usr/bin/env bash
# pytest — the ymir core's tests (plan 318 §6 step 1), run in the locked environment. CI must have uv;
# a local checkout without it says so instead of passing.
if command -v uv >/dev/null 2>&1 || [ -n "${CI:-}" ]; then
  gate pytest "the ymir core's tests (resolver, doctor)" uv run --quiet --frozen --project "$ROOT" pytest -q
else
  printf '  "%s","SKIP","%s"\n' pytest "no uv on this machine — CI runs the core's tests"
fi
