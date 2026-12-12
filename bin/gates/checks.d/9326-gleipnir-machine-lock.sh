#!/usr/bin/env bash
# gleipnir-machine-lock — the primary's machine lock, its pointer and its migration (2026-12-12: red on main, ungated).
gate gleipnir-machine-lock "the primary holds one machine lock, records its pointer, and reaps a dead or recycled holder" \
     bash "$ROOT/.agents/tests/gleipnir-machine-lock.test.sh"
