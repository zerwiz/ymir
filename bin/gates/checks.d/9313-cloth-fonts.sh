#!/usr/bin/env bash
# cloth-fonts — the cloth's faces are served from the house: every face in fonts.css is a woff2 file here, licensed (2026-12-12).
gate cloth-fonts "fonts.css names only woff2 files in midgard/design-system/fonts, under the families tokens.css asks for, with OFL.txt" python3 "$ROOT/tests/test_cloth_fonts.py"
