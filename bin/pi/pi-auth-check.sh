#!/usr/bin/env bash
# pi-auth-check.sh — does this machine's pi have a live key for its own model? Never prints a key.
#
# Reads pi's settings (the default provider and model), its auth.json and models.json, and says for
# each provider whether a credential is there, of what kind, and, for a sign-in, whether it has
# expired. With --probe it makes one real call (`pi -p --no-session -ne`, extensions off so only the
# provider is tested) and names the answer: ok, the key was refused, or the provider's gateway was
# unavailable (an HTTP 503 such as "Inference admission is unavailable" or "Account authentication
# is unavailable", which no key change mends).
#
# Usage:
#   pi-auth-check.sh [--probe] [--model <provider/id>] [--timeout <s>]
#
# Env:
#   PI_AUTH_JSON · PI_SETTINGS_JSON · PI_MODELS_JSON   override the paths under ~/.pi/agent
#   PI_BIN                                             the pi to probe with (default: pi on PATH)
#
# Exit: 0 ok · 2 usage · 3 pi's files or pi itself absent · 4 no credential for the model ·
#       5 the key was refused · 6 the provider was unavailable (503) · 7 the probe failed otherwise.
#
# card:
#   id: pi-auth-check
#   does: say whether pi's default provider has a live credential, and probe one call, without printing a key
#   when: pi 503; inference admission is unavailable; account authentication is unavailable; is the phone's pi key stale; pi auth check; pi model not answering
#   run: bin/pi/pi-auth-check.sh [--probe] [--model <provider/id>]
#   effect: read, network
#   test: bin/pi/tests/test_pi_auth_check.sh
#   markers: probe: ok
#   reason: pi-model-wire.sh writes and proves a new wiring; nothing read an existing one or told a refused key from a gateway outage
# end card
set -u

AGENT="$HOME/.pi/agent"
AUTH="${PI_AUTH_JSON:-$AGENT/auth.json}"
SETTINGS="${PI_SETTINGS_JSON:-$AGENT/settings.json}"
MODELS="${PI_MODELS_JSON:-$AGENT/models.json}"
PI="${PI_BIN:-pi}"
PROBE=0; MODEL=""; TIMEOUT=90

while [ $# -gt 0 ]; do
  case "$1" in
    --probe)   PROBE=1; shift ;;
    --model)   [ $# -ge 2 ] || { echo "--model needs <provider/id>" >&2; exit 2; }; MODEL="$2"; shift 2 ;;
    --timeout) [ $# -ge 2 ] && [ "$2" -gt 0 ] 2>/dev/null || { echo "--timeout needs seconds" >&2; exit 2; }; TIMEOUT="$2"; shift 2 ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

command -v python3 >/dev/null 2>&1 || { echo "absent: python3 (needed to read pi's json)" >&2; exit 3; }
[ -f "$AUTH" ] || { echo "absent: pi's auth file ($AUTH)" >&2; exit 3; }

# The reading: names, kinds and states only. A value is read to say "set" or "empty", never echoed.
report="$(python3 - "$AUTH" "$SETTINGS" "$MODELS" "$MODEL" <<'PY'
import json, os, stat, sys, time
auth_p, settings_p, models_p, want = sys.argv[1:5]
def load(p):
    try:
        with open(p) as f: return json.load(f)
    except FileNotFoundError: return {}
    except Exception as e: print(f"unreadable: {os.path.basename(p)} ({type(e).__name__})"); return {}
auth, settings, models = load(auth_p), load(settings_p), load(models_p)
if want and "/" in want: prov, model = want.split("/", 1)
else: prov, model = settings.get("defaultProvider", ""), want or settings.get("defaultModel", "")
print(f"model: {prov or '(none)'}/{model or '(none)'}")
mode = stat.S_IMODE(os.stat(auth_p).st_mode)
print(f"auth file: mode {mode:o}" + ("" if mode & 0o077 == 0 else " — readable by others; chmod 600 it"))
now = time.time() * 1000
def state(name):
    e = auth.get(name)
    if isinstance(e, dict):
        kind = e.get("type", "?")
        if kind == "oauth" or "access" in e:
            exp = e.get("expires")
            if isinstance(exp, (int, float)) and exp < now:
                return ("oauth", "expired" + (", has a refresh token" if e.get("refresh") else ", no refresh token"))
            return ("oauth", "signed in" if e.get("access") else "empty")
        return (kind, "set" if str(e.get("key", "")).strip() else "empty")
    p = (models.get("providers") or {}).get(name) or {}
    if str(p.get("apiKey", "")).strip(): return ("models.json apiKey", "set")
    if p: return ("models.json", "no key (a keyless local server, or missing)")
    return ("none", "missing")
names = sorted(set(auth) | set((models.get("providers") or {})))
for n in names:
    k, s = state(n)
    print(f"  {'*' if n == prov else ' '} {n}: {k} · {s}")
k, s = state(prov) if prov else ("none", "missing")
ok = s in ("set", "signed in") or s.startswith("expired, has a refresh") or s.startswith("no key (a keyless")
print(f"credential: {'ok' if ok else 'MISSING'} ({k} · {s})")
print(f"__target={prov}/{model}" if prov and model else "__target=")
print(f"__cred={'ok' if ok else 'missing'}")
PY
)"
printf '%s\n' "$report" | grep -v '^__'
target="$(printf '%s\n' "$report" | sed -n 's/^__target=//p')"
cred="$(printf '%s\n' "$report" | sed -n 's/^__cred=//p')"
[ "$cred" = ok ] || exit 4
[ "$PROBE" -eq 1 ] || exit 0

command -v "$PI" >/dev/null 2>&1 || { echo "absent: pi ($PI)"; exit 3; }
[ -n "$target" ] || { echo "probe: no model to probe (settings name none; pass --model)"; exit 4; }
out="$(mktemp)"; trap 'rm -f "$out"' EXIT
timeout "$TIMEOUT" "$PI" -p --no-session -ne --model "$target" "Reply with the single word OK." >"$out" 2>&1
rc=$?
# An excerpt for the reader, with anything shaped like a token blotted out before it is shown.
excerpt="$(tr '\n' ' ' <"$out" | sed -E 's/[A-Za-z0-9_.-]{24,}/<redacted>/g' | cut -c1-200)"
if grep -qi 'inference admission is unavailable\|account authentication is unavailable\|service unavailable\|\b503\b' "$out"; then
  echo "probe: provider-unavailable — the provider's gateway answered 503; a key change does not mend this"
  echo "  said: $excerpt"; exit 6
elif grep -qiE '\b(401|403)\b|unauthori[sz]ed|invalid (api )?key|incorrect api key|authentication failed|forbidden' "$out"; then
  echo "probe: key-refused — the provider refused the credential; renew it through the vault's door"
  echo "  said: $excerpt"; exit 5
elif [ "$rc" -eq 0 ] && grep -q '[[:alnum:]]' "$out"; then
  echo "probe: ok — $target answered"; exit 0
elif [ "$rc" -eq 124 ]; then
  echo "probe: failed — no answer in ${TIMEOUT}s"; exit 7
else
  echo "probe: failed — pi exited $rc"
  echo "  said: $excerpt"; exit 7
fi
