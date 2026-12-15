#!/usr/bin/env bash
# catalog-names — every model named in a live config is one this seat's catalogue serves;
# an unknown name refuses at the door with the nearest listed model named (plan 437, P-0101).
gate catalog-names "every model in a live config is served by this seat's catalogue, and an unknown name names its nearest" \
     bash "$ROOT/bin/gates/tests/test_catalog_names.sh"
