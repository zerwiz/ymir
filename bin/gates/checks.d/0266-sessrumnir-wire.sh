#!/usr/bin/env bash
# sessrumnir-wire
gate sessrumnir-wire "a line posted into a Sessrumnir session is stamped and read back, and a silent app is refused" \
               bash "$ROOT/bin/seat/sessrumnir-wire.sh" --self-test
