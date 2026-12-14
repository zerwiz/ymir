#!/usr/bin/env bash
# judge-place — several judges at once, as many as the seats the governor finds room on will carry (plan 407).
gate judge-place "judges are placed by measured headroom, one per head, and only the heart carries a verdict out" \
               bash "$ROOT/bin/forge/tests/test_judge_place.sh"
