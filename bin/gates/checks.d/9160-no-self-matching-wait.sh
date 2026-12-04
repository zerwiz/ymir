#!/usr/bin/env bash
# no-self-matching-wait — no pgrep -f whose pattern matches its own command line, in scripts and skills (2026-12-03).
gate no-self-matching-wait "no pgrep -f wait matches its own command line (scripts, skills, docs)" \
     bash "$ROOT/bin/gates/tests/test_pgrep_self_match.sh"
