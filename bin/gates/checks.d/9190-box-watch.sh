#!/usr/bin/env bash
# box-watch — the machine's own pressure is watched, the culprit named, and nothing killed (2026-12-03).
box_watch_check() {
  bash "$ROOT/bin/ward/tests/test_box_watch.sh" &&
  bash "$ROOT/bin/fleet/tests/test_power_cap.sh"
}
gate box-watch "the box watch names fork storms, hot and orphaned processes, swap, load and disk; never kills" box_watch_check
