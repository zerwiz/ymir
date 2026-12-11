#!/usr/bin/env bash
# test_security_view.sh — the security scan is a view: it reads the ward's own records and names the mend (plan 259 §15.8).
# Fenced: a temp home, recorded audit and box-watch outputs, a fixture watchtower on a free loopback port.
#
#   · every audit row becomes a finding with its severity, its port or file, and the house's mend where one exists
#   · a declared wide bind is shown as INFO, never as a fault
#   · Vörðr's newest report is read: a check that is not ok is a finding, an old report says its age
#   · a host watch that never ran is not-set, with the command that takes the first look
#   · a door file whose hash changed between two looks is HIGH
#   · box-watch's culprit keeps its stop command; the view runs none of them
#   · the watchtower's red and amber rows are findings; a tower that does not answer is down, naming the road
#   · a HIGH finding exits 1; --json is one document; an unknown flag exits 2
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
V="$ROOT/bin/ward/security-view.py"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/security-view.XXXXXX")"
TOWER_PID=""
trap '[ -n "$TOWER_PID" ] && kill "$TOWER_PID" 2>/dev/null; rm -rf "$TMP"' EXIT
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

H="$TMP/home"; mkdir -p "$H/hodd/memory/ward" "$H/state/ward" "$TMP/tower/doors"
export HOME="$TMP" YMIR_HOME="$H" YMIR_SEAT=testseat SCAN_FLEET_JSON="$TMP/none.json"

cat >"$TMP/audit.out" <<'A'
security-audit[3]{severity,what,detail,remedy}:
  "HIGH","sshd accepts PASSWORDS","PasswordAuthentication yes (base file or a drop-in)","keys only: a drop-in with 'PasswordAuthentication no' (bin/ward/harden.sh plan)"
  "MEDIUM","an unnamed wide bind","0.0.0.0:9999 (python3)","write down why it listens on every interface in config/declared-ports.txt, or bind it to loopback"
  "MEDIUM","a plaintext secret is group/world readable","x.env mode 644","chmod 600 it (the vault holds the encrypted copy)"
security-audit: 3 finding(s) — 0 critical, 1 high
security-audit-notes[1]{port,process,why}:
  "22","","sshd binds every interface; ufw restricts it"
A
printf '{"red": [{"key": "hot:42:1", "line": "pid 42 (miner --x) at 100%% of a core for 30 min; stop it: kill 42"}]}\n' >"$TMP/box.json"

cat >"$H/hodd/memory/ward/2026-01-01.md" <<'R'
# Vörðr — the warden's report
```
warden[7]{check,state}:
  "clock","NOT SYNCHRONISED (ntp_synchronized=no)"
  "the well","ok"
```
R
touch -d '2026-01-01' "$H/hodd/memory/ward/2026-01-01.md"
printf '{"number":1,"unit":"down","rows":[{"text":"gimle-desk down","meta":"unit failed","tone":"red","act":{"type":"door","id":"gimle-desk"}},{"text":"well up","meta":"","tone":""}]}' >"$TMP/tower/doors/services"
printf '{"number":0,"unit":"","rows":[]}' >"$TMP/tower/doors/tunnels"
printf '{"number":0,"unit":"","rows":[{"text":"disk 85%%","meta":"","tone":"amber"}]}' >"$TMP/tower/doors/host"
PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')"
(cd "$TMP/tower" && exec python3 -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1) & TOWER_PID=$!
for _ in $(seq 1 50); do python3 -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:$PORT/doors/host')" 2>/dev/null && break; sleep 0.1; done

export SECURITY_VIEW_AUDIT="$TMP/audit.out" SECURITY_VIEW_BOX="$TMP/box.json" SECURITY_VIEW_TOWER="http://127.0.0.1:$PORT"
out="$(python3 "$V" read --json)"; rc=$?
q() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

[ "$rc" = 1 ] && ok "a HIGH finding exits 1" || bad "a HIGH finding exits 1 (got $rc)"
[ "$(q 'd["seat"]')" = testseat ] && ok "the document names its seat" || bad "seat"
[ "$(q '[f["mend"] for f in d["findings"] if f["what"]=="sshd accepts PASSWORDS"][0]')" = "bin/ward/harden.sh apply --sshd" ] \
  && ok "the audit's sshd finding carries the house's mend" || bad "sshd mend"
[ "$(q '[f["where"] for f in d["findings"] if f["what"]=="an unnamed wide bind"][0]')" = "port 9999" ] \
  && ok "a wide bind names its port" || bad "wide bind port"
[ "$(q '[f["where"] for f in d["findings"] if "plaintext" in f["what"]][0]')" = "x.env" ] \
  && ok "a readable secret names its file" || bad "secret file"
[ "$(q '[f["severity"] for f in d["findings"] if f["what"]=="a wide bind you declared"][0]')" = INFO ] \
  && ok "a declared wide bind is INFO, not a fault" || bad "declared bind"
[ "$(q 'any(f["source"]=="verdr" and "clock" in f["what"] for f in d["findings"])')" = True ] \
  && ok "Vörðr's failing clock check is a finding" || bad "verdr clock"
[ "$(q 'any("days old" in f["what"] for f in d["findings"])')" = True ] \
  && ok "an old warden report says its age" || bad "verdr age"
[ "$(q '[s["state"] for s in d["sources"] if s["id"]=="host-watch"][0]')" = not-set ] \
  && [ "$(q '[f["mend"] for f in d["findings"] if f["source"]=="host-watch"][0]')" = "bin/ward/host-watch.sh run" ] \
  && ok "a host watch that never ran is not-set, with its first-look command" || bad "host-watch not-set"
[ "$(q '[f["mend"] for f in d["findings"] if f["source"]=="box-watch"][0]')" = "kill 42" ] \
  && ok "the box watch's culprit keeps its stop command" || bad "box-watch mend"
[ "$(q '[f["severity"] for f in d["findings"] if f["source"]=="himinbjorg" and "gimle-desk" in f["what"]][0]')" = HIGH ] \
  && [ "$(q '[f["severity"] for f in d["findings"] if f["source"]=="himinbjorg" and "disk" in f["what"]][0]')" = MEDIUM ] \
  && ok "the tower's red row is HIGH and its amber row MEDIUM" || bad "tower rows"
[ "$(q 'd["findings"][0]["severity"]')" = HIGH ] && ok "findings are ordered by severity" || bad "order"

# Two looks, one changed door file -> HIGH.
printf '%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$H/state/ward/host-watch.last"
A64="$(printf 'a%.0s' $(seq 64))"; B64="$(printf 'b%.0s' $(seq 64))"
printf '\n### t1 · host-watch\nworld-bound ports: 0.0.0.0:22\ndoor hashes:\n  %s  /etc/ssh/sshd_config\n' "$A64" >"$H/state/ward/host-watch.log"
printf '\n### t2 · host-watch\nworld-bound ports: 0.0.0.0:22\ndoor hashes:\n  %s  /etc/ssh/sshd_config\n' "$B64" >>"$H/state/ward/host-watch.log"
out="$(python3 "$V" --json)"
[ "$(q '[f["severity"] for f in d["findings"] if "who may enter" in f["what"]][0]')" = HIGH ] \
  && ok "a door file whose hash changed is HIGH" || bad "door hash change"
[ "$(q '[s["state"] for s in d["sources"] if s["id"]=="host-watch"][0]')" = cached ] \
  && ok "a fresh host watch is cached, with its age" || bad "host-watch cached"

# A tower that does not answer is down and names the road, never "nothing found".
kill "$TOWER_PID" 2>/dev/null; wait "$TOWER_PID" 2>/dev/null; TOWER_PID=""
out="$(SECURITY_VIEW_APPS="himinbjorg" python3 "$V" --json)"
[ "$(q '[s["state"] for s in d["sources"] if s["id"]=="himinbjorg"][0]')" = down ] \
  && [ -n "$(q '[s["why"] for s in d["sources"] if s["id"]=="himinbjorg"][0]')" ] \
  && ok "an installed tower that is silent is down, with the reason" || bad "tower down"
out="$(SECURITY_VIEW_APPS="" python3 "$V" --json)"
[ "$(q '[s["state"] for s in d["sources"] if s["id"]=="himinbjorg"][0]')" = not-set ] \
  && ok "a tower that is not installed is not set, never down" || bad "tower not-set"

# An audit that gives nothing is down, not zero.
out="$(SECURITY_VIEW_AUDIT="$TMP/missing" python3 "$V" --json)"
[ "$(q '[s["state"] for s in d["sources"] if s["id"]=="audit"][0]')" = down ] && ok "a missing audit is down" || bad "audit down"

python3 "$V" --nope >/dev/null 2>&1; [ $? = 2 ] && ok "an unknown flag exits 2" || bad "usage exit"
grep -Eq 'subprocess.*(kill|chmod|rm )' "$V" && bad "the view runs a mend" || ok "the view runs no mend"

exit "$fail"
