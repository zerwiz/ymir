#!/usr/bin/env bash
# catalog-names — every model named in a live config is one this seat's catalogue serves;
# an unknown name refuses at the door with the nearest listed model named (plan 437, P-0101).
catalog_names_check() {
  bash "$ROOT/bin/gates/tests/test_catalog_names.sh" &&
  bash "$ROOT/.agents/tests/retired-model-defaults.test.sh"
}
gate catalog-names "every model in a live config is served by this seat's catalogue, and an unknown name names its nearest" catalog_names_check
