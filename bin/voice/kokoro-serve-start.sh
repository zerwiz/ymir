#!/usr/bin/env bash
# defaults-guard: prose-only — $YMIR_HOME appears here only in help, messages or fixtures; nothing here resolves the home
# kokoro-serve-start.sh — the ExecStart of kokoro-serve.service: look at the port, then start the engine on it
# (2026-12-03).
#
# The engine loads its model BEFORE it binds, so a port already held by another program cost a 60 s model load,
# then "bound no port in 60 s", then a restart: one failed start about every 70 s, for days (measured
# 2026-11-25 to 2026-12-03, Errno 98, about 12 CPU-seconds and 470 MB each time). Now the port is looked at
# first. When another program holds it, this says who in one line and exits 75; the unit's
# RestartPreventExitStatus=75 stops the retries, so the unit rests "failed" with the reason in its journal.
#
#   kokoro-serve-start.sh            start the engine (exec), or exit 75 when the port is taken
#   KOKORO_BIN=<path>                the engine (default ~/.local/bin/kokoro) — the tests use a fake
#
# The port comes from bin/voice/kokoro-lib.sh: the one value every client dials (plan 326.0, Rule 07).
# card:
#   id: kokoro-serve-start
#   does: start the Kokoro engine for kokoro-serve.service, or refuse at once with the holder when its port is taken
#   when: start the Kokoro engine for its unit; refuse at once when the port is taken
#   run: bin/voice/kokoro-serve-start.sh
#   effect: read, write, network
#   test: bin/voice/tests/test_kokoro_serve_start.sh
#   reason: a unit's ExecStart cannot source kokoro-lib.sh; kokoro_port_squatter only reports, it does not gate the start
# end card
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'kokoro-serve-start.sh — the ExecStart of kokoro-serve.service: look at the port, then start the engine on it (2026-12-03).'; exit 0 ;; esac; fi
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=kokoro-lib.sh
. "$HERE/kokoro-lib.sh"

port="$(kokoro_port)" || exit 1
if command -v ss >/dev/null 2>&1; then
  line="$(ss -Hltnp "sport = :$port" 2>/dev/null | head -1)"
  if [ -n "$line" ]; then
    pid="$(printf '%s' "$line" | sed -n 's/.*pid=\([0-9]*\).*/\1/p')"
    who="unknown program"
    [ -n "$pid" ] && who="pid $pid ($(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null | sed 's/ *$//' | cut -c1-100))"
    printf 'kokoro-serve: port %s is already held by %s — not retrying. Free the port, or give Kokoro another one (KOKORO_SERVICE_URL in $YMIR_HOME/config/voice.env), then: systemctl --user restart kokoro-serve\n' \
      "$port" "$who" >&2
    exit 75
  fi
fi
exec "${KOKORO_BIN:-$HOME/.local/bin/kokoro}" serve --model full --port "$port"
