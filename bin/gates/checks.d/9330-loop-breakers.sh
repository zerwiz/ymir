#!/usr/bin/env bash
# loop-breakers — the breaker holds in the doors that run the loops, and its wake dedupe loses no wake at the ack (plan 304 phase 4).
loop_breakers_check() { bash "$ROOT/bin/agents/tests/test_breaker_doors.sh" && bash "$ROOT/.agents/tests/saga-wake-drain-classes.test.sh"; }
gate loop-breakers "the loop breakers hold in their doors, and a same-words wake filed between drain and ack survives" loop_breakers_check
