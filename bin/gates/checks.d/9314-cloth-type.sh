#!/usr/bin/env bash
# cloth-type — the cloth's type steps climb without a gap or a tie, and the title step sits between heading and display (2026-12-12).
gate cloth-type "the type steps in tokens.css are size / line-height, climb in order, and s-title sits between s-mono-l and s-display" python3 "$ROOT/tests/test_cloth_type.py"
