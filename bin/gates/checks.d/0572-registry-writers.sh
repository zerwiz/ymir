#!/usr/bin/env bash
# registry-writers — every YAML registry writer inserts under its key and refuses a file that would not parse.
gate registry-writers "a registry writer inserts under projects:, refuses an invalid registry untouched, and validates before and after" \
     bash "$ROOT/bin/records/tests/test_registry_writers.sh"
