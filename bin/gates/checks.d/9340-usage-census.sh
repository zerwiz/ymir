#!/usr/bin/env bash
# usage-census — an uncalled door is found, a verdict is kept, a new uncalled script is refused (plan 416).
usage_census_check() { bash "$ROOT/bin/ward/tests/test_usage_census.sh"; }
gate usage-census "built and unused doors are found, and a new script must name its caller" usage_census_check
