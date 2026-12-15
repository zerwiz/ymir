#!/usr/bin/env bash
# register-guard.sh — a house-voice draft never reaches a client, and a code report is never spoken in it (plan 330).
#
# card:
#   id: register-guard
#   does: refuse a draft for a client, or a report about code, that is written in the house register
#   when: before a client letter is drafted; before a code report is sent
#   run: bin/gates/guards/register-guard.sh [--to ADDRESS] [--subject code] <file|->
#   effect: read
#   test: bin/seat/tests/test_voice_register.sh
#   reason: the language guard judges the tongue, not the register
# end card
#
# It judges prose only (fenced and inline code is data), never rewrites a word, and never quotes the address.
# Exit: 0 passes · 1 refused · 2 usage.
set -u
case "${1-}" in -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
to="" subject="" file=""
while [ $# -gt 0 ]; do case "$1" in
  --to) to="${2-}"; shift 2 ;;
  --subject) subject="${2-}"; shift 2 ;;
  *) file="$1"; shift ;;
esac; done
[ -n "$file" ] || { printf 'register-guard: no draft named\nhelp: register-guard.sh [--to ADDRESS] [--subject code] <file|->\n' >&2; exit 2; }
client=0
[ -n "$to" ] && bash "$ROOT/bin/seat/voice-register.sh" --is-client --to "$to" && client=1
[ "$client" = 1 ] || [ "$subject" = code ] || exit 0
text="$(if [ "$file" = - ]; then cat; else cat -- "$file"; fi)" || exit 2
exec python3 - "$client" "$text" <<'PY'
import re, sys

client, text = sys.argv[1] == "1", sys.argv[2]
prose = re.sub(r"```.*?```|`[^`\n]*`", " ", text, flags=re.S)
# the flavour words: house voice wherever they stand
FLAVOUR = r"\b(delve[sd]?|yonder|unmade|betwixt|athwart|unlooked|whiles|hoard|saga|allfather|the well|the hall|the forge|smithy)\b"
# a client also never sees the house's own names; a code report may name a subsystem
NAMES = r"\b(Rödd|Brokk|Mímir|Eindri|Gimlé|Hlidskjalf|Forseti|Garmr|Norn(?:ir)?|Yggdrasil|plan \d{2,})\b"
found = [m.group(0) for m in re.finditer(FLAVOUR, prose, re.I)]
if client:
    found += [m.group(0) for m in re.finditer(NAMES, prose)]
if not found:
    sys.exit(0)
wanted, bound = ("business", "a draft bound for a client address") if client else ("technical", "a report about code")
words = ", ".join(sorted(set(found), key=str.lower)[:5])
sys.stderr.write(f"register-guard: REFUSED — {bound} is written in the house register ({words}).\n"
                 f"help: write it in the {wanted} register: plain facts, no house words. Nothing was changed.\n")
sys.exit(1)
PY
