#!/usr/bin/env bash
# test_fleet_registry.sh — one row per seat (plan 395 item 19, /api/views/fleet): road, arm, pin and how far behind,
# memory and swap from the watchtower, live workers, units down. A seat or a door that was not read is "unmeasured"
# with its reason — never a zero.
# Hermetic: a temp registry and roads record, canned seat answers (YMIR_FLEET_REGISTRY_PROBES), no ssh.
# Usage: test_fleet_registry.sh · Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }
R="$ROOT/bin/fleet/fleet-registry.sh"
echo "test_fleet_registry"
mkdir -p "$T/home/hodd/data" "$T/home/state" "$T/probes"
cat > "$T/home/hodd/data/fleet.json" <<'EOF'
{"hosts": {"alpha": {"roles": ["dev"], "user": "a", "tailnet": "alpha.example.invalid", "state": "up"},
           "beta":  {"roles": ["heart"], "user": "b", "tailnet": "beta.example.invalid"},
           "gamma": {"roles": ["forge"], "user": "g", "tailnet": "gamma.example.invalid"},
           "delta": {"roles": ["hand"]}}}
EOF
cat > "$T/home/state/fleet-roads.json" <<'EOF'
{"measured_at": 1797000000, "from": "alpha", "fleet": [
 {"host": "alpha", "road": "local", "why": "", "ymir": "deadbeef1 2 days ago", "pin": "release", "load": "1.00/8", "failed_units": ""},
 {"host": "beta", "road": "tailnet", "why": "", "ymir": "deadbeef2 3 days ago", "pin": "release", "load": "0.50/4", "failed_units": "4"},
 {"host": "gamma", "road": "tailnet", "why": "", "ymir": "", "pin": "", "load": "", "failed_units": ""},
 {"host": "delta", "road": "none", "why": "no tailnet name in the registry", "ymir": "", "pin": "", "load": "", "failed_units": ""}]}
EOF
# alpha answers for itself: its pin, the arm, the tower's host door (services not read yet), and its herdr panes
cat > "$T/probes/alpha" <<'EOF'
@@pin
deadbeef1deadbeef1deadbeef1deadbeef1dead 2 days ago
@@arm
helm[1]{seat,role,charter}:
  "Seat One","counsellor","the work"
@@armrc 0
@@host
{"number":2,"unit":"host gauges in alarm","rows":[{"text":"disk 91%","meta":"91% · 9 GiB of 10 GiB","tone":"red"},{"text":"memory 40%","meta":"40% · 4.0 GiB of 10.0 GiB","tone":""},{"text":"swap 97%","meta":"97% · 3.9 GiB of 4.0 GiB","tone":"red"}]}
@@code 200
@@services
{"error":"not measured yet"}
@@code 503
@@canary
{"schema":"ymir.canary.v1","machine":"alpha","at":"2026-12-11T20:30:00Z","green":false,"links":[{"link":"arm","state":"ok"},{"link":"dispatch","state":"broken"}],"needs_you":[{"id":"canary.alpha.dispatch","title":"dispatch is broken on alpha"}]}
@@herdr
{"result":{"panes":[{"pane_id":"w1:p1","agent":"pi","agent_status":"working"},{"pane_id":"w1:p2","agent":"claude","agent_status":"blocked"},{"pane_id":"w1:p3","agent":null,"agent_status":"unknown"},{"pane_id":"w1:p4","agent":"pi","agent_status":"done"}]}}
@@herdrrc 0
@@end
EOF
# gamma was asked over its road just now and did not answer
printf '@@tried\n\n@@why no answer over ssh in 8s\n' > "$T/probes/gamma"
# beta has no canned answer: it was not probed, so it is read from the roads record only
out="$(YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" YMIR_HOST=alpha YMIR_FLEET_REGISTRY_PROBES="$T/probes" timeout 60 bash "$R" --probe)"
check() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); s={x['seat']: x for x in d['seats']}; $1" 2>&1; }

r=$(check 'assert d["view"]=="fleet" and d["version"]==1 and [x["seat"] for x in d["seats"]]==["alpha","beta","gamma","delta"], d') \
  && ok "one row per seat in the registry, in its order" || bad "shape" "$r"
r=$(check 'a=s["alpha"]; assert a["probed"] and a["road"]["kind"]=="local" and a["arm"]=={"state":"held","holder":"Seat One","role":"counsellor"}, a') \
  && ok "this seat: local road, the arm holder from rodd-arm.sh who" || bad "alpha arm" "$r"
r=$(check 'a=s["alpha"]; assert a["memory"]["pct"]==40 and a["swap"]["pct"]==97 and a["swap"]["tone"]=="red", a') \
  && ok "memory and swap from the watchtower's host door" || bad "alpha gauges" "$r"
r=$(check 'a=s["alpha"]; assert a["workers"]=={"live":2,"working":1,"blocked":1}, a["workers"]') \
  && ok "live workers from the seat's own herdr panes (a done pane and a bare shell are not live)" || bad "alpha workers" "$r"
r=$(check 'a=s["alpha"]; assert a["units_down"]=="unmeasured" and "not measured yet" in a["units_why"], a') \
  && ok "a tower that could not read services says why; units down stay unmeasured, never 0" || bad "alpha units" "$r"
r=$(check 'a=s["alpha"]; assert a["pin"]["commit"]=="deadbeef1" and a["pin"]["behind"]=="unmeasured", a["pin"]') \
  && ok "a pin commit this repository does not know: behind is unmeasured" || bad "alpha behind" "$r"
r=$(check 'b=s["beta"]; assert not b["probed"] and b["road"]["kind"]=="tailnet" and b["arm"]=="unmeasured" and b["memory"]=="unmeasured" and b["workers"]=="unmeasured", b') \
  && ok "a seat not probed: road from the record, the rest unmeasured" || bad "beta unprobed" "$r"
r=$(check 'b=s["beta"]; assert b["units_down"]=={"count":4,"of":None,"source":"systemd failed units, roads record"} and b["load"]=="0.50/4", b') \
  && ok "the record's failed units and load are kept, and named as the record" || bad "beta record" "$r"
r=$(check 'g=s["gamma"]; assert g["road"]["kind"]=="none" and g["road"]["why"]=="no answer over ssh in 8s" and g["pin"]["commit"]=="unmeasured", g') \
  && ok "a seat asked now that did not answer: road none, with the reason" || bad "gamma" "$r"
r=$(check 'x=s["delta"]; assert x["declared"] is False and x["road"]["kind"]=="none", x') && ok "a seat with no tailnet name is not declared" || bad "delta" "$r"
r=$(check 'a=s["alpha"]; assert a["state"]=="up" and a["canary"]=={"green":False,"at":"2026-12-11T20:30:00Z","links":2,"broken":["dispatch is broken on alpha"]}, a["canary"]; assert s["beta"]["canary"]=="unmeasured" and s["beta"]["state"]=="unmeasured"') \
  && ok "the registry's derived state and the seat's own canary verdict are carried, not re-judged" || bad "canary/state" "$r"
r=$(check 'assert d["counts"]=={"seats":4,"probed":1,"no_road":1}, d["counts"]') && ok "the counts add up" || bad "counts" "$r"
r=$(printf '%s' "$out" | python3 -c '
import json, sys
d = json.load(sys.stdin)
for x in d["seats"]:
    if not x["probed"]:
        for k in ("memory", "swap", "workers", "arm"):
            assert x[k] == "unmeasured", (x["seat"], k, x[k])
' 2>&1) && ok "nothing unread is ever drawn as a number" || bad "never zero" "$r"
# without --probe only this seat is asked
out2="$(YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" YMIR_HOST=alpha YMIR_FLEET_REGISTRY_PROBES="$T/probes" timeout 60 bash "$R" --toon)"
printf '%s' "$out2" | grep -q '^seats\[4\]' && printf '%s' "$out2" | grep -q '"alpha","local","Seat One"' && ok "--toon: one line per seat" || bad "--toon" "$out2"
# a seat that sleeps: asleep with when it was last seen (asked now, or read from the record), never counted as no road
python3 - "$T" <<'PY'
import json, os, sys, time
t = sys.argv[1]
reg_path = os.path.join(t, "home", "hodd", "data", "fleet.json")
rec_path = os.path.join(t, "home", "state", "fleet-roads.json")
reg = json.load(open(reg_path))
for n in ("beta", "gamma"):
    reg["hosts"][n]["intermittent"] = True
json.dump(reg, open(reg_path, "w"))
rec = json.load(open(rec_path))
for r in rec["fleet"]:
    if r["host"] in ("beta", "gamma"):
        r["last_seen"] = int(time.time()) - 7200
    if r["host"] == "beta":
        r["road"], r["why"] = "asleep", "no answer over ssh in 8s"
json.dump(rec, open(rec_path, "w"))
PY
out="$(YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" YMIR_HOST=alpha YMIR_FLEET_REGISTRY_PROBES="$T/probes" timeout 60 bash "$R" --probe)"
r=$(check 'g=s["gamma"]["road"]; assert g["kind"]=="asleep" and g["why"]=="asleep — last seen 2h ago" and g["last_seen"].endswith("Z"), g') \
  && ok "a sleeping seat asked now: asleep, with when it was last seen" || bad "asleep probed" "$r"
r=$(check 'b=s["beta"]["road"]; assert b["kind"]=="asleep" and b["why"]=="asleep — last seen 2h ago" and b["last_seen"], b') \
  && ok "a sleeping seat read from the record says the same" || bad "asleep record" "$r"
r=$(check 'assert d["counts"]["no_road"]==0, d["counts"]') && ok "a sleeping seat is not counted as no road" || bad "asleep counts" "$r"
bash "$R" --help | grep -q "one row per seat" && ok "--help answers before anything runs" || bad "--help"

printf 'test_fleet_registry: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
