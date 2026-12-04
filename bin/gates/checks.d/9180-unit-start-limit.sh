#!/usr/bin/env bash
# unit-start-limit — every restarting unit Ymir ships stops after a few failed starts (2026-12-03).
gate unit-start-limit "every restarting unit carries StartLimitIntervalSec and StartLimitBurst in [Unit]" \
     bash "$ROOT/bin/gates/tests/test_unit_start_limit.sh"
