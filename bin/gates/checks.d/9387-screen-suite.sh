#!/usr/bin/env bash
# screen-suite — the desktop screen door is proved across Omarchy (Hyprland), Ubuntu GNOME Wayland
# and X11 with recording stand-ins and no live display (plan 455).
gate screen-suite "the screen door's verbs, refusals and ssh session resolution are proved" \
     bash "$ROOT/bin/desktop/tests/test_screen_suite.sh"
