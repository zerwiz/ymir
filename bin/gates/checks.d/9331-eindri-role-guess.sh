#!/usr/bin/env bash
# eindri-role-guess — a brief that asks for work is never guessed onto the read-only judge.
eindri_role_guess_check() { bash "$ROOT/bin/agents/tests/test_eindri_role.sh"; }
gate eindri-role-guess "a brief that asks for work is never guessed onto the read-only judge" eindri_role_guess_check
