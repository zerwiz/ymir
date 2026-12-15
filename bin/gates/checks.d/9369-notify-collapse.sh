#!/usr/bin/env bash
# notify-collapse — a loud source gets one collapse line an hour, not one per event.
gate notify-collapse "a loud source gets one collapse line an hour" \
     bash "$ROOT/bin/notify/tests/test_send_collapse.sh"
