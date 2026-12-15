#!/usr/bin/env bash
# browserkill-self-test — the kill tracer carries a kernel self-test and fails install on a field rename (plan 444, P-0085).
gate browserkill-self-test "the kill tracer's installer runs a kernel self-test before seating the probe" \
     bash "$ROOT/bin/ward/tests/test_browserkill_install.sh"
