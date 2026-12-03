#!/usr/bin/env bash
# herdr-unit-lib.sh — the ONE text of the herdr server's user unit, for every door that seats it
# (bin/forge/review-seat.sh · bin/seat/arm-seat.sh). SOURCE-ONLY: it defines one function.
#
#   herdr_server_unit_write <unit-dir>     write <unit-dir>/herdr-server.service
herdr_server_unit_write() {  # <unit-dir>
  cat >"$1/herdr-server.service" <<UNIT
[Unit]
Description=herdr server — the panes outlive every client (the house's seats live in them)
StartLimitIntervalSec=600
StartLimitBurst=5

[Service]
Type=simple
# A server already running is not a fault: the guard sleeps instead of starting a second one.
ExecStart=/bin/bash -lc 'herdr status server >/dev/null 2>&1 && exec sleep infinity || exec herdr server'
Restart=on-failure
RestartSec=15

[Install]
WantedBy=default.target
UNIT
}
