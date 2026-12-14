#!/usr/bin/env bash
# mode.sh — the library of modes: install a way of working into your home (plan 347).
# card:
#   id: mode-library
#   does: list, install, update and check a way of working (a mode) in your own home
#   when: set up a mode; install the sweep; arm holder mode; which modes are there
#   run: bin/agents/mode.sh install <mode>
#   effect: write
#   reason: no door copies a way of working into a home; the close matches list models, modes of a seat, or machines
# end card
#
#   mode.sh list | show <mode> | install <mode> | update [<mode>] | check [<mode>]
# Exit: 0 ok · 1 refused · 2 usage
exec python3 "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/mode.py" "$@"
