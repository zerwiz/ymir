#!/usr/bin/env bash
# gate-timing — every gate is timed and one over 70% of the limit becomes a P-row (plan 445 item 4, P-0130).
gate gate-timing "a gate over 70% of the timing limit is named, and files one P-row (deduplicated)" \
     bash "$ROOT/bin/gates/tests/test_gate_timing.sh"
