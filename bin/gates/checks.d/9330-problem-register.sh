#!/usr/bin/env bash
# problem-register — the problem register's door refuses a rumour (plan 424's guard).
#
# A row with no evidence or no owner, a reused id, and state=guard with guard=none are refused; an add touches no
# existing row and keeps N true; every write goes through the home door. Runs in a throwaway home.
gate problem-register "the register's door refuses a row with no evidence, no owner or a reused id (plan 424)" \
     bash "$ROOT/bin/gates/checks/problem-register-check.sh"
