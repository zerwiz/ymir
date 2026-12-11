#!/usr/bin/env bash
# readme-claims — every path the feature catalogue names exists, and a planted missing one is refused.
# A gate of its own: guards.sh reports docs-claims-guard as INHERITED when a push did not touch the page.
gate readme-claims-test "a catalogue entry that names a missing path is refused" python3 "$ROOT/bin/gates/tests/test_readme_claims.py"
gate readme-claims "every path the feature catalogue and its pages name exists" bash "$ROOT/bin/gates/checks/readme-claims.sh" --catalogue
