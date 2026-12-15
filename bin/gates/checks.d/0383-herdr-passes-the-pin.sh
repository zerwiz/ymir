#!/usr/bin/env bash
# herdr-passes-the-pin — every pane herdr seats states the pin for its child (plan 435; P-0171).
gate herdr-passes-the-pin "a pane is told BROKK_ROOT_OVERRIDE=<pin> and BROKK_HOME=<home>, not the server's inherited profile" \
     bash "$ROOT/bin/seat/tests/test_herdr_passes_the_pin.sh"
