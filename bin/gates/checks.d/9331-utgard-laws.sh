#!/usr/bin/env bash
# utgard-laws — the box's laws that need no engine to prove (plan 402, 2026-12-14).
gate utgard-laws "a box has no SSH agent, engine socket or host path; microvm is refused without a kernel wall; rm never destroys unpulled commits" \
     bash "$ROOT/tests/test_utgard_laws.sh"
