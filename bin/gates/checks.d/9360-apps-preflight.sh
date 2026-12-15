#!/usr/bin/env bash
# apps-preflight — apps.sh preflight names its first refusal, install refuses a failing app, and one
# AppArmor profile covers the apps home, the pin and bwrap (plan 446, P-0194/P-0102/P-0099/P-0100).
gate apps-preflight "preflight names userns/AppArmor/GPU/runtime refusals; the profile covers the pin and bwrap; install refuses a failed probe" \
     bash -c 'bash "$1/bin/apps/tests/test_apps_preflight.sh" && python3 "$1/bin/apps/tests/test_sandbox_step.py" && python3 "$1/bin/apps/tests/test_apps.py"' _ "$ROOT"
