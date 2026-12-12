#!/usr/bin/env bash
# cloth-contrast — every text token of the cloth meets WCAG AA on every canvas and wash it is drawn on (2026-12-12).
gate cloth-contrast "the cloth's text tokens are read: AA (4.5:1) on the stone and its washes; --ymir-text-3 and --ymir-danger are marks, not words" python3 "$ROOT/tests/test_cloth_contrast.py"
