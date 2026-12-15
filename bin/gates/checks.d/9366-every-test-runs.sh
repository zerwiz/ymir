#!/usr/bin/env bash
# every-test-runs — every test_*.sh and *.test.* belongs to exactly one gate (plan 445 item 1, P-0131).
gate every-test-runs "every live test belongs to exactly one gate, or the frozen legacy list; the meta-test catches an unlisted test" \
     bash -c 'bash "$1/bin/gates/tests/test_every_test_runs.sh" && bash "$1/bin/gates/tests/test_every_test_runs_selftest.sh"' _ "$ROOT"
