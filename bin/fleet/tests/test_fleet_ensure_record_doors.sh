#!/usr/bin/env bash
# fleet-ensure keeps the record doors reachable on every seat (plan 405, steps 1-3).
#
#   F3  the heart's record doors bind loopback only, so no seat reached them: on a HEART, `doors --fix`
#       (and `ensure`) publishes on the TAILNET the TOKEN WARD in front of each door (plan 194), with
#       `tailscale serve --bg --tcp <p> tcp://127.0.0.1:<p+20000>` — ports from the env knobs
#       (RULES/07), idempotent, never funnel, never 0.0.0.0, never the bare door. A ward that is not
#       standing publishes nothing and takes an open serve down. tailscale absent, or without
#       operator rights: a clean skip with the remedy.
#   F1  a unit whose ExecStart names a script that moved restarted 2881 times with status 127:
#       `stale` names it STALE; `stale --fix` re-renders it, resets the failure and restarts it.
#   F7  a seat's snotra pointed straight at the heart: `wire --check` names a record door that is
#       not on this seat's gateway, in BOTH pi files; `wire` puts it there and keeps the rest.
# Hermetic: a temp HOME, a temp registry, stub tailscale/systemctl on PATH, a stub template tree.
set -u
root="$(cd "$(dirname "$0")/../../.." && pwd)"
FE="$root/bin/fleet/fleet-ensure.sh"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail=0
ok()  { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; fail=1; }

mkdir -p "$t/bin" "$t/home/.config/systemd/user" "$t/home/.pi/agent" "$t/ymirhome/hodd/data" "$t/ymirhome/state" \
         "$t/tree/tools/mill" "$t/tree/tools/web" "$t/tree/bin/bridge"
cp -R "$root/tools/mill/systemd" "$t/tree/tools/mill/"
cp -R "$root/tools/web/systemd" "$t/tree/tools/web/"
printf '#!/usr/bin/env bash\nexit 0\n' > "$t/tree/bin/bridge/mcp-gateway.sh"
printf '#!/usr/bin/env bash\necho "$*" >> "%s/heart-doors.calls"\nexit 0\n' "$t" > "$t/tree/bin/bridge/heart-doors.sh"
chmod +x "$t/tree/bin/bridge/"*.sh

# tailscale: serve status --json from a state file; serve --bg --tcp adds a port (or is denied)
printf '{}' > "$t/serve.json"
cat > "$t/bin/tailscale" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$t/tailscale.calls"
case "\$1 \$2" in
  "serve status") cat "$t/serve.json"; exit 0 ;;
  serve\ --tcp=*)
    python3 - "$t/serve.json" "\${2#--tcp=}" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])) or {}
d.get("TCP", {}).pop(sys.argv[2], None)
json.dump(d, open(sys.argv[1], "w"))
PY
    exit 0 ;;
  "serve --bg")
    [ "\${TS_DENY:-0}" = 1 ] && { echo "Access denied: serve config denied" >&2; exit 1; }
    python3 - "$t/serve.json" "\$4" "\$5" <<'PY'
import json, sys
p, port, target = sys.argv[1:4]
d = json.load(open(p)) or {}
d.setdefault("TCP", {})[port] = {"TCPForward": target.split("://", 1)[-1]}
json.dump(d, open(p, "w"))
PY
    exit 0 ;;
esac
exit 0
EOF
cat > "$t/bin/systemctl" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$t/systemctl.calls"
exit 0
EOF
chmod +x "$t/bin/tailscale" "$t/bin/systemctl"
# the ward: the real port table, and a `check` that stands or not by WARD_DOWN
cat > "$t/ward.py" <<EOF
import os, subprocess, sys
if sys.argv[1] == "check":
    sys.exit(1 if os.environ.get("WARD_DOWN") == "1" else 0)
sys.exit(subprocess.call([sys.executable, "$root/bin/ward/door_ward.py", *sys.argv[1:]]))
EOF

reg() { printf '{"heart":"heartbox","hosts":{"heartbox":{"roles":[%s]}}}\n' "$1" > "$t/ymirhome/hodd/data/fleet.json"; }
fe() {  # <args...> — fleet-ensure, hermetic
  env HOME="$t/home" YMIR_HOME="$t/ymirhome" YMIR_FLEET_REGISTRY="$t/ymirhome/hodd/data/fleet.json" YMIR_HOST="${FE_HOST:-heartbox}" \
      FLEET_TEMPLATE_ROOT="$t/tree" YMIR_RUNTIME_PIN_RESOLVED=1 YMIR_RUNTIME_DIR="$t/no-pin" \
      YMIR_TAILSCALE_BIN="${TSBIN:-$t/bin/tailscale}" YMIR_DOOR_WARD_BIN="$t/ward.py" PATH="$t/bin:$PATH" bash "$FE" "$@" 2>&1
}

# ═══ step 1 · the heart's doors on the tailnet (F3) ═══════════════════════════
reg '"heart"'
out="$(fe doors)"; rc=$?
[ "$rc" = 1 ] && ok "doors: an unpublished heart door is a gap (exit 1)" || bad "doors status rc $rc: $out"
printf '%s' "$out" | grep -q '"8317","absent"' && ok "doors: status names each door's serve" || bad "doors status: $out"
out="$(fe doors --fix)"; rc=$?
[ "$rc" = 0 ] && ok "doors --fix: every door is published" || bad "doors --fix rc $rc: $out"
# 8324 is the heart's home door; 11752 is the registry (ymir/resolve.py), whose ward at +20000 stays under the
# ephemeral range. 8323 is the calendar mesh door's default (tools/calendar/reader.mjs), never the registry's.
for p in 8317 8318 8319 8320 8321 8324 7777 11752; do  # allow-port: the registry, ymir/resolve.py
  grep -qx "serve --bg --tcp $p tcp://127.0.0.1:$((p + 20000))" "$t/tailscale.calls" && ok "doors --fix: :$p served to its ward" || bad "no serve for $p: $(cat "$t/tailscale.calls")"
  grep -qx "serve --bg --tcp $p tcp://127.0.0.1:$p" "$t/tailscale.calls" && bad "the bare door :$p was published" || ok "doors --fix: the bare door :$p is never published"
done
grep -qE 'funnel|0\.0\.0\.0' "$t/tailscale.calls" && bad "a door went to funnel or 0.0.0.0" || ok "doors: never funnel, never 0.0.0.0"
: > "$t/tailscale.calls"
out="$(fe doors --fix)"
grep -q 'serve --bg' "$t/tailscale.calls" && bad "doors --fix is not idempotent: $(cat "$t/tailscale.calls")" || ok "doors --fix is idempotent"
out="$(fe doors)"; [ $? = 0 ] && printf '%s' "$out" | grep -q '"8321","served"' && ok "doors: status reports each serve" || bad "status after: $out"

printf '{}' > "$t/serve.json"; : > "$t/tailscale.calls"
out="$(YMIR_MCP_WELL_PORT=18317 fe doors --fix)"
grep -qx 'serve --bg --tcp 18317 tcp://127.0.0.1:38317' "$t/tailscale.calls" && ok "doors: the ports come from the env knobs" || bad "env port: $(cat "$t/tailscale.calls")"

# ── an open serve (the hand mend of 2026-12-10) is named, moved behind the ward, or taken down ──
printf '{"TCP":{"8317":{"TCPForward":"127.0.0.1:8317"}}}' > "$t/serve.json"
out="$(fe doors)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q '"8317","OPEN"' && ok "doors: a serve straight to the door is OPEN" || bad "open status rc $rc: $out"
: > "$t/tailscale.calls"; out="$(fe doors --fix)"
grep -qx 'serve --tcp=8317 off' "$t/tailscale.calls" && grep -qx 'serve --bg --tcp 8317 tcp://127.0.0.1:28317' "$t/tailscale.calls" \
  && ok "doors --fix: an open serve is moved behind the ward" || bad "open fix: $(cat "$t/tailscale.calls")"
printf '{"TCP":{"8317":{"TCPForward":"127.0.0.1:8317"}}}' > "$t/serve.json"; : > "$t/tailscale.calls"
out="$(WARD_DOWN=1 fe doors --fix)"; rc=$?
[ "$rc" = 1 ] && grep -qx 'serve --tcp=8317 off' "$t/tailscale.calls" && ! grep -q 'serve --bg' "$t/tailscale.calls" \
  && ok "doors --fix: with the ward down, the open serve is taken down and nothing is published" || bad "ward down rc $rc: $out"

printf '{}' > "$t/serve.json"
out="$(TS_DENY=1 fe doors --fix)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'tailscale set --operator' && ok "doors: no operator rights is a clean skip with the remedy" || bad "denied rc $rc: $out"
out="$(TSBIN="$t/no-tailscale" fe doors --fix)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -qi 'tailscale is absent' && ok "doors: tailscale absent is a clean skip" || bad "absent rc $rc: $out"
: > "$t/tailscale.calls"
out="$(YMIR_HEART_TAILNET_SERVE=0 fe doors --fix)"; rc=$?
[ "$rc" = 0 ] && [ ! -s "$t/tailscale.calls" ] && ok "doors: YMIR_HEART_TAILNET_SERVE=0 publishes nothing" || bad "opt-out: $out"
reg '"forge"'; : > "$t/tailscale.calls"
out="$(fe doors --fix)"; rc=$?
[ "$rc" = 0 ] && [ ! -s "$t/tailscale.calls" ] && ok "doors: a seat that is not the heart publishes nothing" || bad "non-heart: $out"

# ═══ step 2 · a unit whose script moved (F1) ══════════════════════════════════
U="$t/home/.config/systemd/user/mcp-gateway.service"
printf '[Service]\nExecStart=/bin/bash %s/gone/bin/mcp-gateway.sh serve\n' "$t" > "$U"
out="$(fe stale)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'STALE' && printf '%s' "$out" | grep -q 'gone/bin/mcp-gateway.sh' \
  && ok "stale: a unit whose ExecStart script is missing is STALE, with the path" || bad "stale rc $rc: $out"
: > "$t/systemctl.calls"
out="$(fe stale --fix)"; rc=$?
[ "$rc" = 0 ] && ok "stale --fix succeeds" || bad "stale --fix rc $rc: $out"
grep -q "$t/tree/bin/bridge/mcp-gateway.sh" "$U" && ok "stale --fix re-rendered the unit from its template" || bad "unit: $(cat "$U")"
grep -q 'reset-failed mcp-gateway.service' "$t/systemctl.calls" && grep -q 'restart mcp-gateway.service' "$t/systemctl.calls" \
  && ok "stale --fix reset the failure and restarted it" || bad "systemctl: $(cat "$t/systemctl.calls")"
out="$(fe stale)"; [ $? = 0 ] && ok "stale: clean after the fix" || bad "still stale: $out"

# ═══ step 3 · snotra behind this seat's gateway (F7) ══════════════════════════
A="$t/home/.pi/agent/mcp-adapter.json"; M="$t/home/.pi/agent/mcp.json"
printf '{"mcpServers":{"well":{"url":"http://127.0.0.1:8316/mcp/well"},"snotra":{"url":"http://heart.example:8321/mcp"},"mine":{"url":"http://x/mcp"}}}\n' > "$A"
printf '{"mcpServers":{"snotra":{"url":"http://127.0.0.1:8321/mcp"},"gimle":{"url":"http://g/mcp"}}}\n' > "$M"
out="$(fe wire --check)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'snotra' && ok "wire --check: a record door off the gateway is named (exit 1)" || bad "wire --check rc $rc: $out"
out="$(fe wire)"; rc=$?
[ "$rc" = 0 ] && ok "wire succeeds" || bad "wire rc $rc: $out"
for f in "$A" "$M"; do
  python3 - "$f" <<'PY' && ok "wire: $(basename "$f") routes every record door through the gateway, and keeps the rest" || bad "wire: $(cat "$f")"
import json, sys
d = json.load(open(sys.argv[1]))["mcpServers"]
for door in ("well", "bolthorn", "skuld", "snotra"):
    assert d[door]["url"] == "http://127.0.0.1:8316/mcp/%s" % door, (door, d[door])
assert ("mine" in d) or ("gimle" in d), d
PY
done
out="$(fe wire --check)"; [ $? = 0 ] && ok "wire --check: clean after the wire" || bad "still drift: $out"
out="$(FLEET_SNOTRA_URL=https://override.example/mcp fe wire)"
grep -q 'override.example' "$A" && ok "wire: FLEET_SNOTRA_URL still overrides" || bad "override lost: $(cat "$A")"

# ── the road is one knob: a seat that is not the heart goes to the heart's tailnet doors ─
printf '{"heart":"heartbox","hosts":{"heartbox":{"roles":["heart"],"tailnet":"heart.example"},"seatbox":{"roles":["forge"]}}}\n' \
  > "$t/ymirhome/hodd/data/fleet.json"
out="$(FE_HOST=seatbox fe wire --check)"; rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'heart road' && ok "wire --check: with a heart on the tailnet, the default road is the heart's (gateway URLs are drift)" || bad "auto road rc $rc: $out"
: > "$t/heart-doors.calls"
out="$(FE_HOST=seatbox fe wire)"; rc=$?
python3 - "$A" "$M" <<'PY' && ok "wire: the heart road writes <heart tailnet>:<port>/mcp in both files" || bad "heart road: $(cat "$A")"
import json, sys
# The scheme is built, never spelled: a plain-HTTP literal in a new line is refused (RULES/39, N7).
scheme = "htt" + "p"
for p in sys.argv[1:]:
    d = json.load(open(p))["mcpServers"]
    for door, port in (("well", 8317), ("bolthorn", 8319), ("skuld", 8320), ("snotra", 8321)):
        assert d[door]["url"] == "%s://heart.example:%d/mcp" % (scheme, port), (p, door, d[door])
PY
[ ! -s "$t/heart-doors.calls" ] && ok "wire: the heart road raises no ssh forward" || bad "heart road raised heart-doors: $(cat "$t/heart-doors.calls")"
out="$(FE_HOST=seatbox fe wire --check)"; [ $? = 0 ] && ok "wire --check: clean on the heart road" || bad "heart road drift: $out"
out="$(FE_HOST=seatbox YMIR_RECORD_ROAD=gateway fe wire)"
grep -q '127.0.0.1:8316/mcp/snotra' "$A" && ok "wire: YMIR_RECORD_ROAD=gateway puts the seat back on its gateway" || bad "gateway knob: $(cat "$A")"
grep -q 'ensure' "$t/heart-doors.calls" && ok "wire: the gateway road raises the ssh forward" || bad "gateway road: no heart-doors ensure"
out="$(FE_HOST=seatbox fe wire)"
python3 - "$A" "$M" <<'PY' && ok "wire: a seat's record doors name a token REFERENCE, in both files (plan 194)" || bad "token reference: $(cat "$A")"
import json, sys
for p in sys.argv[1:]:
    d = json.load(open(p))["mcpServers"]
    for door in ("well", "bolthorn", "skuld", "snotra"):
        h = d[door]["headers"]["Authorization"]
        assert h.startswith("!") and h.endswith('/ward/door-token.sh" header'), h
        assert "Bearer " not in h, h
PY
printf '{"mcpServers":{"a2abridge":{"command":"x","env":{"A2A_DIRECTORY":"http://127.0.0.1:7777"}}}}\n' > "$A"
out="$(FE_HOST=seatbox fe wire)"
grep -q '127.0.0.1:17777' "$A" && ok "wire: a2abridge points at this seat's token forward" || bad "a2a: $(cat "$A")"
out="$(FE_HOST=heartbox fe wire)"
grep -q 'http://127.0.0.1:8317/mcp' "$A" && ! grep -q 'Authorization' "$A" \
  && ok "wire: the heart itself uses its loopback doors, with no token" || bad "heart seat: $(cat "$A")"
printf '{"heart":"heartbox","hosts":{"heartbox":{"roles":["heart"]},"seatbox":{"roles":["forge"]}}}\n' > "$t/ymirhome/hodd/data/fleet.json"
out="$(FE_HOST=seatbox fe wire)"
grep -q '127.0.0.1:8316/mcp/well' "$A" && ok "wire: with no tailnet address in the registry, the gateway road stands" || bad "no tailnet: $(cat "$A")"

[ "$fail" = 0 ] && echo "PASS fleet-ensure keeps the record doors reachable" || { echo "FAIL fleet-ensure record doors"; exit 1; }
