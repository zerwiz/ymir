#!/usr/bin/env bash
# ext-api — extensions speak Pi's real tool API.
ext_api_check() {
  bash "$ROOT/bin/gates/checks/extension-api-check.sh" --quiet &&
  node --test "$ROOT/.pi/extensions/constellation/load.test.ts" "$ROOT/.pi/extensions/constellation/registry.test.ts"
}
gate ext-api    "extensions speak Pi's real tool API"          ext_api_check
