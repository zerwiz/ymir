#!/usr/bin/env bash
# nidhogg-break — Níðhöggr's rung-1 steer is submitted and read back, or filed not delivered (P-0160).
gate nidhogg-break "a loop-breaker steer is submitted with Enter and read back before it claims steered" \
     bash "$ROOT/bin/gates/tests/test_nidhogg_break.sh"
