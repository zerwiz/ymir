#!/usr/bin/env bash
# eir-source-hooks — Eir sees and mends a source clone with no git hooks (P-0137 on a seat).
gate eir-source-hooks "the gates row reads the source clone's hooks too, not only the pin's" \
     bash "$ROOT/bin/agents/tests/test_eir_source_hooks.sh"
