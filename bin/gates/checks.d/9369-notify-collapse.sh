#!/usr/bin/env bash
# notify-collapse — a loud source gets one collapse line an hour, not one per event.
notify_collapse_check() {
  bash "$ROOT/bin/notify/tests/test_send_collapse.sh" &&
  bash "$ROOT/bin/notify/tests/test_alarm_tiers.sh" &&
  bash "$ROOT/bin/notify/tests/test_wake_gate.sh"
}
gate notify-collapse "a loud source gets one collapse line an hour" notify_collapse_check
