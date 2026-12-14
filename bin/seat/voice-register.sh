#!/usr/bin/env bash
# voice-register.sh — which register for this person, channel, subject and reader? (plan 330, plan 329)
#
# card:
#   id: voice-register
#   does: answer which register (house, plain, terse, technical, teaching, business) a text is written in, and why
#   when: writing to a client or a new channel; a report about code; nobody knows which voice to use
#   run: bin/seat/voice-register.sh [--person P] [--channel C] [--subject S] [--to ADDRESS] [--plain]
#   effect: read
#   test: bin/seat/tests/test_voice_register.sh
#   reason: the voice was a paragraph honoured by goodwill; this is the one place the choice is resolved
# end card
#
# The store is <home>/config/voice.yaml (template .agents/config/voice.yaml.example). The ladder:
#   subject code -> technical · subject business -> business      (laws, above everything)
#   a client's address -> business                               (the reader outranks the sender)
#   the subject's row · the channel's row · the person's row · the file's default · plain
#   --is-client   exit 0 only when --to names a client
#   --plain       print the register name alone
set -u
case "${1-}" in -h|--help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/bin/vault/hoard-lib.sh" 2>/dev/null || true
HOME_R="${YMIR_HOME:-}"; [ -n "$HOME_R" ] || ymir_home_root HOME_R 2>/dev/null || true
exec python3 - "${HOME_R:-}" "$@" <<'PY'
import os, re, sys

args, opts = sys.argv[2:], {"person": "", "channel": "", "subject": "", "to": ""}
plain = only_client = False
while args:
    a = args.pop(0)
    if a == "--plain":
        plain = True
    elif a == "--is-client":
        only_client = True
    elif a.lstrip("-") in opts and a.startswith("--") and args:
        opts[a[2:]] = args.pop(0)
    else:
        sys.exit(f"voice-register: unknown argument {a}\nhelp: voice-register.sh --help")

store, note = {}, ""
path = os.path.join(sys.argv[1], "config", "voice.yaml") if sys.argv[1] else ""
if path and os.path.isfile(path):
    try:
        import yaml
        store = yaml.safe_load(open(path)) or {}
    except Exception as exc:  # an unreadable store is said, never silently read as house
        note = f"config/voice.yaml is unreadable ({type(exc).__name__})"

def client(address: str) -> bool:
    for mail in re.findall(r"[^\s@,;<>]+@[^\s@,;<>]+", address.lower()):
        for row in store.get("clients") or []:
            row = str(row).lower()
            if mail == row or (row.startswith("@") and mail.endswith(row)):
                return True
    return False

if only_client:
    sys.exit(0 if client(opts["to"]) else 1)

def row(table, key):
    return (store.get(table) or {}).get(key) if key else None

subject, person, channel = opts["subject"], opts["person"], opts["channel"]
if subject == "code":
    register, why = "technical", "code is always technical"
elif subject == "business":
    register, why = "business", "a business subject is always business"
elif client(opts["to"]):
    register, why = "business", "the reader is a client"
elif row("subjects", subject):
    register, why = row("subjects", subject), f"subject {subject}"
elif row("channels", channel):
    register, why = row("channels", channel), f"channel {channel}"
elif row("people", person):
    register, why = row("people", person), f"person {person}"
elif store.get("default"):
    register, why = store["default"], "the home's default"
else:
    register, why = "plain", note or "no register is written down"
if register not in ("house", "plain", "terse", "technical", "teaching", "business"):
    register, why = "plain", f"'{register}' is not one of the six registers"
print(register if plain else f'register[1]{{register,because}}:\n  "{register}","{why}"')
PY
