# The arm connects a lost channel again in place

**Date:** 2026-12-14 · **Component:** seat (`bin/seat/arm-seat.sh`, `bin/seat/tests/test_arm_autoboot.sh`)

## What was wrong

When nothing held the Telegram channel, the watch ended the unit with exit 1. On a machine where another client
polled the same bot (HTTP 409), the transport stopped about a minute after each connect. After four restarts in 15
minutes the unit hit its start limit. It stayed `failed`, and nothing watched the arm.

## What changed

The watch types `/telegram-connect` again in the arm's pane. The wait doubles after each try, from 90 seconds up to
24 minutes. A lost pi process still ends the unit. The second poller itself is not found by this change.

## Proof

`bash bin/seat/tests/test_arm_autoboot.sh`: 93 passed, with a new case where the channel is lost under the watch.
