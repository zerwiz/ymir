#!/usr/bin/env bash
# fleet-registry.sh — one row per seat of the fleet registry: road, arm holder, pin and how far behind, memory and
# swap, live workers, units down (plan 395 item 19; what /api/views/fleet serves and Landviði's Fleet app reads).
#
#   bin/fleet/fleet-registry.sh            JSON; this machine read now, every other seat from the last roads record
#   bin/fleet/fleet-registry.sh --probe    the same, and each seat with a road is also asked now, over that road
#   bin/fleet/fleet-registry.sh --toon     one line per seat, for a person
#
# A reader, never a collector. Each value comes from a record or a door the house already keeps:
#   road, pin commit, load, failed units   the last roads measurement (bin/fleet/fleet-status.sh, fleet-roads.json)
#   arm holder                             the seat's own `bin/voice/rodd-arm.sh who`
#   pin behind                             git, here: commits between the seat's pin and this machine's origin/main
#   memory, swap, units down               Himinbjörg's doors on the seat (127.0.0.1:3896/doors/{host,services})
#   live workers                           the seat's own herdr pane list
#   state (up | dark), gpu                 the registry itself, as registry-check.sh derive wrote it (plan 318)
#   canary                                 the seat's last canary cycle, <state>/canary/latest.json (plan 392)
# A seat that was not read, or a door that is not there, says "unmeasured" with the reason. Never a zero.
#
# Env: YMIR_FLEET_REGISTRY · YMIR_FLEET_ROADS_FILE · YMIR_TOWER_URL (default http://127.0.0.1:3896) ·
#      YMIR_FLEET_REGISTRY_TIMEOUT (seconds per seat, default 8) · YMIR_FLEET_REGISTRY_PROBES (a folder of canned
#      probe answers, one file per seat; tests only) · YMIR_HOST
#
# card:
#   id: fleet-registry
#   does: one row per seat: road, arm holder, pin and how far behind, memory and swap, live workers, units down
#   when: fleet registry; every seat in one view; which seat is behind; memory per seat; who holds the arm on each seat
#   run: bin/fleet/fleet-registry.sh --probe
#   effect: read, network
#   test: bin/fleet/tests/test_fleet_registry.sh
#   outputs: JSON {view, version, seats[]} (docs/features/the-fleet-views.md)
#   reason: fleet-status.sh measures roads, pin and load only; this joins that record with the arm, the tower's doors and herdr, per seat, without a collector of its own
# end card
set -u
case "${1-}" in -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$ROOT/bin/vault/hoard-lib.sh"; ymir_home_root HOME_DIR
# shellcheck source=road-lib.sh
. "$ROOT/bin/fleet/road-lib.sh"
REG="${YMIR_FLEET_REGISTRY:-$HOME_DIR/hodd/data/fleet.json}"
STATE_DIR=""; hoard_state_dir STATE_DIR 2>/dev/null || true
RECORD="${YMIR_FLEET_ROADS_FILE:-${STATE_DIR:-$HOME_DIR/state}/fleet-roads.json}"
LIMIT="${YMIR_FLEET_REGISTRY_TIMEOUT:-8}"
TOWER="${YMIR_TOWER_URL:-http://127.0.0.1:3896}"
CANNED="${YMIR_FLEET_REGISTRY_PROBES:-}"
PROBE_ALL=0; MODE=json
for a in "$@"; do case "$a" in --probe) PROBE_ALL=1 ;; --toon) MODE=toon ;; --json) MODE=json ;; esac; done
[ -r "$REG" ] || { printf '{"view":"fleet","version":1,"error":"no fleet registry at the home","seats":[]}\n'; exit 0; }

# What a seat answers about itself: read-only, no secret, no write. Sections are marked so one missing door never
# shifts another's answer.
PROBE='pin="${YMIR_RUNTIME_DIR:-$HOME/ymir-runtime}"
printf "@@pin\n"; git -C "$pin" log -1 --format="%H %cr" 2>/dev/null
printf "@@arm\n"; bash "$pin/bin/voice/rodd-arm.sh" who 2>/dev/null; printf "@@armrc %s\n" "$?"
for d in host services; do printf "@@%s\n" "$d"; curl -s -m 3 -w "\n@@code %{http_code}\n" "__TOWER__/doors/$d" 2>/dev/null || printf "\n@@code 000\n"; done
printf "@@canary\n"; S=""; . "$pin/bin/vault/hoard-lib.sh" 2>/dev/null && hoard_state_dir S 2>/dev/null; [ -n "$S" ] && cat "$S/canary/latest.json" 2>/dev/null; printf "\n"
printf "@@herdr\n"; H="$(command -v herdr || ls "$HOME/.local/bin/herdr" "$HOME/.cargo/bin/herdr" 2>/dev/null | head -1)"
[ -n "$H" ] && "$H" pane list 2>/dev/null; printf "\n@@herdrrc %s\n" "$([ -n "$H" ] && echo 0 || echo 127)"
printf "@@end\n"'
PROBE="${PROBE//__TOWER__/$TOWER}"

me="$(road_self)"
SSH_OPTS=(); road_ssh_opts SSH_OPTS
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
python3 - "$REG" > "$TMP/hosts" <<'PY'
import json, sys
for name, h in ((json.load(open(sys.argv[1])).get("hosts")) or {}).items():
    print("\x1f".join([name, h.get("user") or "", h.get("tailnet") or ""]))
PY
while IFS=$'\x1f' read -r name user tail; do
  (
    out="$TMP/probe.$name"
    if [ -n "$CANNED" ]; then
      [ -r "$CANNED/$name" ] && cp "$CANNED/$name" "$out" || printf '@@why not probed (no canned answer)\n' > "$out"
    elif [ "$name" = "$me" ]; then
      timeout "$LIMIT" bash -c "$PROBE" > "$out" 2>/dev/null || printf '@@why the local probe did not answer in %ss\n' "$LIMIT" >> "$out"
    elif [ "$PROBE_ALL" != 1 ]; then
      printf '@@why not probed: read from the roads record (ask with ?probe=1)\n' > "$out"
    elif [ -z "$tail" ] || [ -z "$user" ]; then
      printf '@@why no road in the registry\n' > "$out"
    else
      printf '@@tried\n' > "$out"
      timeout "$LIMIT" "$(road_ssh_bin)" "${SSH_OPTS[@]}" "$user@$tail" "bash -lc '$(printf %s "$PROBE" | sed "s/'/'\\\\''/g")'" \
        </dev/null >> "$out" 2>/dev/null || printf '\n@@why no answer over ssh in %ss\n' "$LIMIT" >> "$out"
    fi
  ) &
done < "$TMP/hosts"
wait

git -C "$ROOT" rev-parse origin/main > "$TMP/main" 2>/dev/null || true
KIND="$(road_kind)" MODE="$MODE" ME="$me" REG="$REG" RECORD="$RECORD" TMPD="$TMP" ROOTD="$ROOT" python3 - <<'PY'
import json, os, re, subprocess, sys, time

U = "unmeasured"
me, tmp, root = os.environ["ME"], os.environ["TMPD"], os.environ["ROOTD"]
sys.path.insert(0, os.path.join(root, "bin", "fleet"))
sys.dont_write_bytecode = True
from roads_record import why_of  # one owner for how a sleeping seat is worded
hosts = (json.load(open(os.environ["REG"])).get("hosts")) or {}
try:
    record = json.load(open(os.environ["RECORD"]))
except (OSError, ValueError):
    record = {}
rec_rows = {r.get("host"): r for r in record.get("fleet") or []}
rec_at = record.get("measured_at")
main = open(os.path.join(tmp, "main")).read().strip() if os.path.exists(os.path.join(tmp, "main")) else ""
iso = lambda t: time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t)) if t else None


def sections(text):
    out, cur = {}, None
    for ln in text.splitlines():
        m = re.match(r"^@@(\w+)(?: (.*))?$", ln)
        if m:
            key, val = m.group(1), m.group(2)
            if key == "tried":
                out["tried"] = True
                continue
            if key in ("armrc", "code", "herdrrc", "why"):
                out.setdefault(key + ":" + (cur or ""), val or "")
                if key == "why":
                    out["why"] = val or ""
                continue
            cur = key
            out.setdefault(cur, [])
            continue
        if cur:
            out[cur].append(ln)
    return out


def behind(sha):
    if not sha or not main:
        return U
    try:
        r = subprocess.run(["git", "-C", root, "rev-list", "--count", "%s..%s" % (sha, main)], capture_output=True, text=True, timeout=5)
        return int(r.stdout.strip()) if r.returncode == 0 else U
    except (subprocess.SubprocessError, ValueError):
        return U


def door(s, name):
    """A tower door's JSON, or (None, why). A 503 carries the tower's own reason."""
    code = s.get("code:" + name, "")
    body = "\n".join(s.get(name) or []).strip()
    if name not in s:
        return None, "not read"
    if code in ("", "000"):
        return None, "no watchtower answers on this seat"
    try:
        d = json.loads(body) if body else {}
    except ValueError:
        return None, "the tower answered %s with no JSON" % code
    if code != "200":
        return None, "the tower could not read it: %s" % (d.get("error") or d.get("why") or code)
    return d, ""


def gauge(d, word):
    for row in (d or {}).get("rows") or []:
        t = row.get("text", "")
        if t.startswith(word + " "):
            m = re.search(r"(\d+)%", t)
            if m:
                return {"pct": int(m.group(1)), "detail": row.get("meta") or "", "tone": row.get("tone") or ""}
            return {"pct": None, "detail": t, "tone": row.get("tone") or ""}
    return None


seats = []
for name, h in hosts.items():
    s = sections(open(os.path.join(tmp, "probe." + name)).read()) if os.path.exists(os.path.join(tmp, "probe." + name)) else {}
    rec = rec_rows.get(name) or rec_rows.get(name + " (this)") or {}
    probed = "end" in s
    why = s.get("why", "") if not probed else ""
    road_kind = "local" if name == me else (os.environ.get("KIND") or "tailnet") if probed else (rec.get("road") or U)
    road_why, road_at = rec.get("why") or None, (iso(rec_at) if rec else None)
    if probed or name == me:
        road_why, road_at = None, iso(int(time.time()))
    elif s.get("tried"):  # asked just now over its road, and it did not answer: that is the road's state now
        road_kind = "asleep" if h.get("intermittent") is True else "none"
        road_why, road_at = why, iso(int(time.time()))
    seen = rec.get("last_seen")
    if road_kind == "asleep":
        road_why = why_of({"road": "asleep", "last_seen": seen})
    # pin: the seat's own word when it answered now, else the record
    pin_sha, pin_age = "", ""
    if probed and s.get("pin") and s["pin"][0].strip():
        pin_sha, _, pin_age = s["pin"][0].strip().partition(" ")
    elif rec.get("ymir"):
        pin_sha, _, pin_age = rec["ymir"].partition(" ")
    # arm: TOON from rodd-arm.sh who; rc 3 is nobody holds it
    arm = U
    if probed:
        rc = s.get("armrc:arm", "")
        rows = [ln for ln in s.get("arm") or [] if ln.startswith("  \"")]
        if rows:
            vals = json.loads("[" + rows[0].strip() + "]")
            arm = {"state": "held", "holder": vals[0], "role": vals[1] if len(vals) > 1 else None}
        elif rc == "3":
            arm = {"state": "vacant", "holder": None, "role": None}
    host_d, host_why = door(s, "host") if probed else (None, why or "not probed")
    svc_d, svc_why = door(s, "services") if probed else (None, why or "not probed")
    mem, swap = gauge(host_d, "memory"), gauge(host_d, "swap")
    # live workers: the seat's own herdr panes that hold an agent
    workers = U
    if probed and s.get("herdrrc:herdr") == "0":
        try:
            d = json.loads("\n".join(s.get("herdr") or []) or "{}")
            panes = (d.get("result") or {}).get("panes") or d.get("panes") or []
            st = [p.get("agent_status") or "" for p in panes if p.get("agent")]
            workers = {"live": sum(1 for x in st if x in ("working", "blocked", "idle")),
                       "working": st.count("working"), "blocked": st.count("blocked")}
        except ValueError:
            workers = U
    if svc_d is not None:
        units = {"count": int(svc_d.get("number") or 0), "of": len(svc_d.get("rows") or []), "source": "himinbjorg"}
    elif str(rec.get("failed_units", "")).isdigit():
        units = {"count": int(rec["failed_units"]), "of": None, "source": "systemd failed units, roads record"}
    else:
        units = U
    # the canary's own last cycle on that seat (plan 392): which link of the road broke, never re-judged here
    canary = U
    if probed:
        try:
            c = json.loads("\n".join(s.get("canary") or []) or "null")
        except ValueError:
            c = None
        if isinstance(c, dict) and c.get("schema", "").startswith("ymir.canary"):
            canary = {"green": bool(c.get("green")), "at": c.get("at"),
                      "links": len(c.get("links") or []),
                      "broken": [n.get("title") or n.get("id") for n in c.get("needs_you") or []]}
    seats.append({
        "seat": name,
        "roles": h.get("roles") or [],
        "state": h.get("state") or U,      # up | dark, derived from the machines (registry-check.sh derive)
        "gpu": h.get("gpu") or None,
        "this_machine": name == me,
        "declared": bool(h.get("tailnet")),
        "probed": probed,
        "why": why or (rec.get("why") or None),
        "road": {"kind": road_kind, "why": road_why, "measured_at": road_at,
                 "last_seen": iso(seen) if road_kind == "asleep" else None},
        "record_measured_at": iso(rec_at) if rec else None,
        "arm": arm,
        "pin": {"commit": pin_sha[:9] or U, "age": pin_age or None, "kind": rec.get("pin") or None,
                "behind": behind(pin_sha), "behind_of": "origin/main %s here" % main[:9] if main else U},
        "load": rec.get("load") or U,
        "memory": mem if mem else U,
        "swap": swap if swap else U,
        "memory_why": None if mem else host_why,
        "workers": workers,
        "units_down": units,
        "units_why": None if svc_d is not None else svc_why,
        "canary": canary,
    })

view = {"view": "fleet", "version": 1, "from": me, "measured_at": iso(int(time.time())),
        "roads_measured_at": iso(rec_at) if rec_at else None, "seats": seats,
        "counts": {"seats": len(seats), "probed": sum(1 for x in seats if x["probed"]),
                   "no_road": sum(1 for x in seats if x["road"]["kind"] == "none" and x["declared"])}}
if os.environ.get("MODE") == "toon":
    print("seats[%d]{seat,road,arm,pin,behind,memory,swap,workers,units_down}:" % len(seats))
    v = lambda x, k=None: U if x == U else (x.get(k) if k else x)
    for x in seats:
        arm = U if x["arm"] == U else (x["arm"]["holder"] or "vacant")
        mem = U if x["memory"] == U else "%s%%" % x["memory"]["pct"]
        sw = U if x["swap"] == U else "%s%%" % x["swap"]["pct"]
        wk = U if x["workers"] == U else x["workers"]["live"]
        ud = U if x["units_down"] == U else x["units_down"]["count"]
        print("  " + ",".join(json.dumps(str(c), ensure_ascii=False) for c in (x["seat"], x["road"]["kind"], arm, x["pin"]["commit"], x["pin"]["behind"], mem, sw, wk, ud)))
else:
    print(json.dumps(view, ensure_ascii=False))
PY
