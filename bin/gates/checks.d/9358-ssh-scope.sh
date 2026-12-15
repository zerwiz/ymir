#!/usr/bin/env bash
# ssh-scope — ssh sessions and ssh-forced commands enter the build-nice ceiling on a declaring seat (P-0185).
gate ssh-scope "an ssh session on a declaring seat is adopted under the ceiling and an undeclared one is left alone" \
     bash "$ROOT/bin/seat/tests/test_ssh_scope.sh"
