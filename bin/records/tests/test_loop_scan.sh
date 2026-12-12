#!/usr/bin/env bash
# test_loop_scan.sh — repeated work is found in past sessions and errands and proposed as a room (plan 259 §15.8).
# Fenced: a temp home (outbox, session index, errand reports), a stub home-sync that records what it is asked.
#
#   · a house door run by hand in five sessions on five days is a command room, with the path and the evidence
#   · a call made inside an errand, the house's plumbing, a gate, and a script already scheduled are left out
#   · a word in <home>/config/loop-scan.ignore leaves its work out
#   · the same ask typed on five days is an agent room; the same errand sent five times is one too
#   · a closing notice written by a script about an errand is not grouped as work
#   · the schedule is read from when the work was done (weekdays at the usual hour)
#   · accept writes room.yaml, prompt.md and evidence.md under bilskirnir/proposals/<id>/ through begin → ship
#   · accept refuses an unknown id and a proposal already filed (exit 3); a source with no data is not-set
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
L="$ROOT/bin/records/loop-scan.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/loop-scan.XXXXXX")"; trap 'rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

H="$TMP/home"; mkdir -p "$H/state/sessions/outbox" "$H/state/eindri-reports" "$H/config"
export HOME="$TMP" YMIR_HOME="$H" YMIR_SEAT=seat-one SCAN_FLEET_JSON="$TMP/none" LOOP_SCAN_TZ=UTC \
       SCAN_NOW="$(date -u -d '2026-12-12T12:00:00Z' +%s)" LOOP_SCAN_HOME_SYNC="bash $TMP/sync.sh"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/sync.log"\n' "$TMP" >"$TMP/sync.sh"
printf 'apps.sh\n' >"$H/config/cron.yaml"
printf '# words this seat never wants proposed\nprivatething\n' >"$H/config/loop-scan.ignore"

python3 - "$H/state/sessions/outbox/seat-one.ndjson" <<'PY'
import json, sys
rows = []
days = ["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-07"]   # Mon..Thu, then Mon
def call(day, sid, scripts, errand=""):
    rows.append({"kind": "call", "seat": "seat-one", "sid": sid, "ts": f"{day}T09:15:00Z", "harness": "claude",
                 "project": "p", "errand": errand, "tool": "bash", "scripts": scripts, "is_error": False})
for i, d in enumerate(days):
    call(d, f"s{i}", ["saga-wake-drain.sh"])                      # by hand, five sessions, five days -> a room
    call(d, f"s{i}", ["reply.sh"])                                # plumbing
    call(d, f"s{i}", ["secret-scan.sh"])                          # a gate
    call(d, f"s{i}", ["apps.sh"])                                 # already scheduled
    call(d, f"s{i}", ["gather.sh"], errand="some-errand")         # inside an errand
    call(d, f"s{i}", ["privatething-sync.sh"])                    # ignored by the seat
    call(d, f"s{i}", ["not-a-house-door.sh"])                     # another repository's helper
call(days[0], "s0", ["saga-wake-drain.sh"])
open(sys.argv[1], "w").write("\n".join(json.dumps(r) for r in rows) + "\n")
PY

python3 - "$H/state/sessions/index.db" <<'PY'
import sqlite3, sys, calendar, time
c = sqlite3.connect(sys.argv[1])
c.execute("CREATE TABLE sessions(id TEXT PRIMARY KEY, title TEXT, started REAL, confidential INTEGER DEFAULT 0)")
for i, d in enumerate(["2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"]):
    t = calendar.timegm(time.strptime(d + " 10:00", "%Y-%m-%d %H:%M"))
    c.execute("INSERT INTO sessions VALUES(?,?,?,0)", (f"claude:{i}", f"Check the overnight builds and report {i}", t))
    c.execute("INSERT INTO sessions VALUES(?,?,?,0)", (f"claude:sub{i}", "Subagent: check the overnight builds", t))
c.commit()
PY

for i in 1 2 3 4 5; do
  printf '# review-pr-10%s — review the open pull request\n\nverdict\n' "$i" >"$H/state/eindri-reports/review-pr-10$i.md"
  touch -d "2026-12-0$i 08:00" "$H/state/eindri-reports/review-pr-10$i.md"
  printf '# sindri-x-%s — finished without a terminal word\n' "$i" >"$H/state/eindri-reports/sindri-x-$i.md"
  touch -d "2026-12-0$i 08:00" "$H/state/eindri-reports/sindri-x-$i.md"
done

out="$(python3 "$L" read --json)"; rc=$?
q() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
[ "$rc" = 0 ] && ok "read exits 0" || bad "read exit $rc"
ids="$(q '" ".join(p["id"] for p in d["proposals"])')"
case " $ids " in *" loop-saga-wake-drain "*) ok "a door run by hand on five days is proposed" ;; *) bad "door not proposed: $ids" ;; esac
[ "$(q '[p["command"] for p in d["proposals"] if p["id"]=="loop-saga-wake-drain"][0]')" = "bin/time/saga-wake-drain.sh" ] \
  && ok "a command room names the door's path" || bad "command path"
[ "$(q '[p["evidence"]["count"] for p in d["proposals"] if p["id"]=="loop-saga-wake-drain"][0]')" = 6 ] \
  && [ "$(q '[p["evidence"]["days"] for p in d["proposals"] if p["id"]=="loop-saga-wake-drain"][0]')" = 5 ] \
  && ok "the evidence counts the runs and the days" || bad "evidence counts"
[ "$(q '[p["schedule"]["cron"] for p in d["proposals"] if p["id"]=="loop-saga-wake-drain"][0]')" = "0 9 * * 1-5" ] \
  && ok "work done on weekdays at nine is proposed for weekdays at nine" || bad "schedule: $(q '[p["schedule"] for p in d["proposals"]][0]')"
for gone in reply secret-scan apps gather privatething not-a-house-door; do
  case " $ids " in *"loop-$gone"*) bad "left out: $gone" ;; *) ok "left out: $gone" ;; esac
done
case " $ids " in *" ask-check-overnight-builds-report "*) ok "the same ask on five days is an agent room" ;; *) bad "ask: $ids" ;; esac
[ "$(q '[p["kind"] for p in d["proposals"] if p["id"].startswith("ask-")][0]')" = agent ] && ok "an ask is an agent room" || bad "ask kind"
case " $ids " in *" errand-review-open-pull-request "*) ok "the same errand sent five times is proposed" ;; *) bad "errand: $ids" ;; esac
case " $ids " in *"terminal-word"*) bad "a closing notice was grouped as work" ;; *) ok "a closing notice is not work" ;; esac

# accept: filed through begin -> ship, in the shape of a room
python3 "$L" accept loop-saga-wake-drain --json >"$TMP/accept.json"; rc=$?
P="$H/bilskirnir/proposals/loop-saga-wake-drain"
[ "$rc" = 0 ] && [ -f "$P/room.yaml" ] && [ -f "$P/prompt.md" ] && [ -f "$P/evidence.md" ] \
  && ok "accept files room.yaml, prompt.md and evidence.md" || bad "accept files (exit $rc): $(cat "$TMP/accept.json")"
grep -q '^kind: command$' "$P/room.yaml" && grep -q 'cron: "0 9 \* \* 1-5"' "$P/room.yaml" && grep -q '^status: proposed$' "$P/room.yaml" \
  && ok "room.yaml carries kind, schedule and status" || bad "room.yaml: $(cat "$P/room.yaml")"
[ "$(head -1 "$TMP/sync.log")" = begin ] && grep -q '^ship bilskirnir: propose room loop-saga-wake-drain (loop-scan) bilskirnir/proposals/loop-saga-wake-drain/room.yaml' "$TMP/sync.log" \
  && ok "the home is edited through begin, then ship with the named paths" || bad "sync log: $(cat "$TMP/sync.log")"
python3 "$L" accept loop-saga-wake-drain >/dev/null 2>&1; [ $? = 3 ] && ok "a proposal already filed is refused" || bad "refile"
python3 "$L" accept no-such-room >/dev/null 2>&1; [ $? = 3 ] && ok "an unknown id is refused" || bad "unknown id"
python3 "$L" accept 'Bad Id' >/dev/null 2>&1; [ $? = 2 ] && ok "a malformed id is a usage error" || bad "malformed id"
out="$(python3 "$L" read --json)"
case " $(q '" ".join(p["id"] for p in d["proposals"])') " in *" loop-saga-wake-drain "*) bad "a filed proposal is proposed again" ;; *) ok "a filed proposal is not proposed again" ;; esac

# no data: every source says not-set
out="$(YMIR_HOME="$TMP/empty" python3 "$L" read --json)"
[ "$(q '",".join(s["state"] for s in d["sources"])')" = "not-set,not-set,not-set" ] && ok "a seat with no records is not-set, never zero" || bad "empty sources"
exit "$fail"
