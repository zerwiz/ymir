#!/usr/bin/env bash
# vexa-health.sh — one command that says whether a local Vexa works: model, calendar, transcription, bots.
#
#   vexa-health.sh [--no-chat]     exit 0 when every line is OK
#
# model         the model door answers, the agent containers reach it, and one real agent chat turn
#               (as a health-only Vexa user; --no-chat skips the turn)
# calendar      the house calendar reads, the mirror's timer runs, every upcoming meeting is in Vexa
# transcription Vexa is set to its own local Whisper, and it transcribes a probe
# bots          meeting-api and runtime are healthy, the bot image is there, the bot door answers.
#               No bot is sent to any meeting.
# Reads ~/.config/ymir/vexa (written by vexa-services.sh). Prints no secret.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
set -uo pipefail
. "$ROOT/systems/snotra/services/vexa/vexa-lib.sh"
case "${1-}" in -h|--help) awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "${BASH_SOURCE[0]}"; exit 0 ;; esac
CHAT=1; [ "${1-}" = "--no-chat" ] && CHAT=0
CFG="${XDG_CONFIG_HOME:-$HOME/.config}/ymir/vexa"
[ -f "$CFG/services.env" ] || { echo "vexa-health: not installed (vexa-services.sh install)" >&2; exit 2; }
# shellcheck disable=SC1091
. "$CFG/services.env"
for v in VEXA_ENV_FILE VEXA_GO_MODEL VEXA_PROJECT VEXA_GO_PROXY_PORT VEXA_API_URL VEXA_MIRROR_STATE VEXA_CALENDAR_DOOR YMIR_HOME; do
  [ -n "${!v:-}" ] || { echo "vexa-health: services.env has no $v; run vexa-services.sh install again" >&2; exit 2; }
done
vexa_port API_GATEWAY_HOST_PORT "$VEXA_ENV_FILE" >/dev/null && vexa_port ADMIN_API_PORT "$VEXA_ENV_FILE" >/dev/null || exit 2
export CFG CHAT VEXA_ENV_FILE VEXA_GO_MODEL VEXA_PROJECT VEXA_GO_PROXY_PORT VEXA_API_URL VEXA_MIRROR_STATE VEXA_CALENDAR_DOOR YMIR_HOME
FAIL=0
row() { printf '%-13s %-4s %s\n' "$1" "$2" "$3"; [ "$2" = OK ] || FAIL=1; }

# --- model, transcription, bots: asked of Vexa itself ------------------------
while IFS=$'\t' read -r name state why; do row "$name" "$state" "$why"; done < <(python3 -I - <<'PY'
import json, os, subprocess, urllib.error, urllib.parse, urllib.request
e = os.environ
env = dict(l.rstrip("\n").split("=", 1) for l in open(e["VEXA_ENV_FILE"]) if "=" in l and not l.startswith("#"))
project, model = e["VEXA_PROJECT"], e["VEXA_GO_MODEL"]
gw = e["VEXA_API_URL"]
admin = "http://127.0.0.1:" + env["ADMIN_API_PORT"].split("#")[0].strip()
def read(path):
    with open(path) as fh:
        return fh.read().strip()
def call(url, headers=None, body=None, timeout=60, method=None):
    req = urllib.request.Request(url, None if body is None else json.dumps(body).encode(),
                                 {"content-type": "application/json", **(headers or {})}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as reply:
            return reply.status, reply.read().decode(errors="replace")
    except urllib.error.HTTPError as err:
        return err.code, err.read().decode(errors="replace")
    except Exception as err:
        return 0, type(err).__name__
def inside(container, code):
    out = subprocess.run(["docker", "exec", "-i", f"{project}-{container}-1", "python3", "-"],
                         input=code, capture_output=True, text=True, timeout=200)
    return out.returncode, (out.stdout.strip() or out.stderr.strip()[-200:])
def say(name, ok, why):
    print(f"{name}\t{'OK' if ok else 'FAIL'}\t{why}", flush=True)

# model
def model_check():
    token = read(e["CFG"] + "/proxy.token")
    status, _ = call("http://127.0.0.1:" + e["VEXA_GO_PROXY_PORT"] + "/v1/messages", {"authorization": "Bearer " + token},
                     {"model": model, "max_tokens": 16, "messages": [{"role": "user", "content": "Say ok"}]})
    if status != 200:
        return say("model", False, f"the model door answered HTTP {status}")
    status, body = call(admin + "/internal/settings/models", {"X-Internal-Secret": env["INTERNAL_API_SECRET"]})
    cfg = json.loads(body).get("value", {}) if status == 200 else {}
    if cfg.get("mode") != "custom" or cfg.get("model") != model:
        return say("model", False, "Vexa's custom endpoint setting is not the model door")
    code, out = inside("agent-api", "import urllib.request as u\n"
                       f"print(u.urlopen({cfg['base_url'] + '/health'!r}, timeout=10).status)")
    if code or out != "200":
        return say("model", False, "the agent containers cannot reach the model door")
    if e["CHAT"] != "1":
        return say("model", True, f"{model} answers; chat turn skipped")
    head = {"X-Admin-API-Key": env["ADMIN_TOKEN"]}
    email = "health-test@example.com"
    status, body = call(admin + "/admin/users", head, {"email": email})
    if status not in (200, 201):
        return say("model", False, f"cannot make the health user (HTTP {status})")
    uid = json.loads(body)["id"]
    status, body = call(f"{admin}/admin/users/{uid}/tokens?scopes=bot,tx,browser&name=health", head, method="POST")
    if status not in (200, 201):
        return say("model", False, f"cannot mint the health key (HTTP {status})")
    key = {"X-API-Key": json.loads(body)["token"]}
    call(gw + "/agent/workspace/init", key, {}, method="POST")
    status, body = call(gw + "/agent/chat", key, {"prompt": "Reply with exactly the word: pong",
                                                  "session": "health"}, timeout=180)
    events = []
    for line in body.splitlines():
        if line.startswith("data: "):
            try:
                events.append(json.loads(line[6:]))
            except ValueError:
                pass
    errors = [ev for ev in events if "error" in str(ev.get("type", "")).lower() or ev.get("is_error")]
    spoken = " ".join(str(ev.get(k, "")) for ev in events for k in ("text", "delta", "content", "result"))
    ok = status == 200 and "pong" in spoken.lower() and not errors
    say("model", ok, f"{model}: a real agent chat turn answered" if ok else
        f"agent chat failed (HTTP {status}, {len(events)} events)")

# transcription
def transcription_check():
    code, out = inside("meeting-api", r'''
import io, json, math, os, struct, urllib.request, wave
url = os.environ.get("TRANSCRIPTION_SERVICE_URL", "")
buf = io.BytesIO()
with wave.open(buf, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
    w.writeframes(b"".join(struct.pack("<h", int(3000 * math.sin(i / 6))) for i in range(16000)))
b = "ymirprobe"
body = (f'--{b}\r\nContent-Disposition: form-data; name="file"; filename="p.wav"\r\nContent-Type: audio/wav\r\n\r\n'.encode()
        + buf.getvalue() + f'\r\n--{b}\r\nContent-Disposition: form-data; name="model"\r\n\r\nwhisper-1\r\n--{b}--\r\n'.encode())
tok = os.environ.get("TRANSCRIPTION_SERVICE_TOKEN", "")
req = urllib.request.Request(url.rstrip("/") + "/v1/audio/transcriptions", body,
    {"content-type": f"multipart/form-data; boundary={b}", "authorization": "Bearer " + tok, "x-api-key": tok})
r = urllib.request.urlopen(req, timeout=180)
json.load(r)
print(url)
''')
    status, body = call(admin + "/internal/settings/transcription", {"X-Internal-Secret": env["INTERNAL_API_SECRET"]})
    override = (json.loads(body).get("value") or {}).get("url") if status == 200 else "?"
    def local(url):  # the stack's own transcription service, named on its own network
        return urllib.parse.urlsplit(url).hostname == "transcription"
    if code or not local(out):
        return say("transcription", False, "the local Whisper does not answer, or Vexa is not set to it")
    if override and not local(override):
        return say("transcription", False, "a platform setting points transcription elsewhere")
    say("transcription", True, "local Whisper transcribed a probe")

# bots
def bots_check():
    for name in ("meeting-api", "runtime"):
        out = subprocess.run(["docker", "inspect", f"{project}-{name}-1", "--format", "{{.State.Health.Status}}"],
                             capture_output=True, text=True)
        if out.stdout.strip() != "healthy":
            return say("bots", False, f"{name} is not healthy")
    image = env.get("BROWSER_IMAGE", "")
    if not image or subprocess.run(["docker", "image", "inspect", image], capture_output=True).returncode:
        return say("bots", False, "the bot image is not on this machine")
    status, _ = call(gw + "/bots/status", {"X-API-Key": read(e["CFG"] + "/api.key")})
    if status != 200:
        return say("bots", False, f"the bot door answered HTTP {status}")
    say("bots", True, "bot service healthy, image present (no bot sent)")

for check, name in ((model_check, "model"), (transcription_check, "transcription"), (bots_check, "bots")):
    try:
        check()
    except Exception as err:
        say(name, False, "the check could not run: " + type(err).__name__)
PY
)

# --- calendar ------------------------------------------------------------------
if ! systemctl --user is-active -q ymir-vexa-calendar.timer; then
  row calendar FAIL "the mirror timer is not running"
elif systemctl --user is-failed -q ymir-vexa-calendar.service; then
  row calendar FAIL "the last mirror run failed: journalctl --user -u ymir-vexa-calendar"
elif out="$(VEXA_API_KEY_FILE="$CFG/api.key" python3 -I "${XDG_DATA_HOME:-$HOME/.local/share}/ymir/vexa/calendar-mirror.py" --check 2>&1)"; then
  row calendar OK "${out#calendar-mirror: }"
else
  row calendar FAIL "${out#calendar-mirror: }"
fi

[ "$FAIL" = 0 ]
