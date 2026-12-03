#!/usr/bin/env bash
# card:
#   id: google-doc-read
#   does: read a Google Doc, every tab, as text or .docx, through a signed-in account
#   when: read a Google Doc; open a docs.google.com link; private Google document; meeting notes in Google Docs
#   run: bin/mail/gdoc.sh <url> [--account <address>]
#   effect: read, network
#   markers: result: PASS (bin/mail/gdoc.sh --self-test)
# end card
# gdoc.sh — read a Google Doc, every tab, with no browser (plan 398 F2).
#
#   gdoc.sh <url|id> [--account ADDR] [--format txt|docx] [--out PATH]
#   gdoc.sh --self-test
#
# The account's stored grant (bin/mail/connect.sh) is used; the grant needs drive.readonly, which
# `connect.sh setup --account ADDR` asks for. With no --account every signed-in account is tried.
# When no grant can read it, the fallback is the operator's own signed-in browser:
#   firefox --new-tab "<doc url without /edit…>/export?format=docx"   (lands in Downloads)
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$(command -v python3 || echo /usr/bin/python3)"
exec "$PY" "$DIR/gna_gdoc.py" "$@"
