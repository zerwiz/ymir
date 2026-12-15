#!/usr/bin/env bash
# huginn-web-up — Huginn's door raises its stack without a pre-written override and raises SearXNG (plan 444, P-0149).
gate huginn-web-up "Huginn's door writes the container-law override and raises SearXNG instead of refusing" \
     bash "$ROOT/bin/fleet/tests/test_huginn_web_up.sh"
