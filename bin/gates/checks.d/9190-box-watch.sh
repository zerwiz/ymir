#!/usr/bin/env bash
# box-watch — the machine's own pressure is watched, the culprit named, and nothing killed (2026-12-03).
gate box-watch "the box watch names fork storms, hot and orphaned processes, swap, load and disk; never kills" \
     bash "$ROOT/bin/ward/tests/test_box_watch.sh"
