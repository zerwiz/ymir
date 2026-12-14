#!/usr/bin/env bash
# test_seat_report.sh — plan 334 phase A: one read-only seat report. A fixture repo, home and herdr; nothing is sent.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
g() { git -c user.email=t@example.com -c user.name=t -c init.defaultBranch=main "$@"; }
g init -q --bare "$T/origin.git"; g clone -q "$T/origin.git" "$T/repo" 2>/dev/null
( cd "$T/repo" && g commit -q --allow-empty -m one && g push -q origin HEAD:main && g branch pinned HEAD &&
  g commit -q --allow-empty -m two && g push -q origin HEAD:main && g checkout -q -b only-here &&
  g commit -q --allow-empty -m mine )
g -C "$T/repo" worktree add -q --detach "$T/pin" pinned
mkdir -p "$T/state" "$T/home/config"
addr="192.0.2"".7"; url="http""://$addr:8080/a"   # built here so the public tree holds no literal address
printf '%s\t1\tsignal\tk1\tagent x to the arm holder: see %s for a@example.com at %s in /home/x/y\n' "$(($(date +%s)-100))" "$url" "$addr" >"$T/state/.wake-queue"
printf 'a second line of the same entry\n%s\t2\tsignal\tk2\tsecond\n' "$(date +%s)" >>"$T/state/.wake-queue"
printf '# c\n06:00 bin/a.sh\n@heart Mon 09:15 bin/c.sh\n@every:15 bin/d.sh\nbadtime bin/b.sh\n' >"$T/home/config/cron.yaml"
cat >"$T/herdr" <<'SH'
#!/usr/bin/env bash
echo '{"result":{"agents":[{"agent":"claude","agent_status":"working","cwd":"/x/.yggdrasil/fix-a","pane_id":"w1:p1"},{"agent":"pi","agent_status":"idle","cwd":"/x","pane_id":"w1:p2"}]}}'
SH
chmod +x "$T/herdr"
run() { SEAT_REPORT_REPO="$T/repo" SEAT_REPORT_PIN="$1" SEAT_REPORT_STATE="$T/state" SEAT_REPORT_CRON="$T/home/config/cron.yaml" \
  SEAT_REPORT_HERDR="$2" YMIR_OFFLINE="${3:-0}" bash "$ROOT/bin/fleet/seat-report.sh" --json; }
pass=0; fail=0
want() { if python3 -I -c "import json,sys; d=json.loads(sys.argv[1]); sys.exit(0 if ($3) else 1)" "$2" 2>/dev/null; then
  pass=$((pass+1)); printf '  ok   %s\n' "$1"; else fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "$2"; fi; }
r="$(run "$T/pin" "$T/herdr")"
want "it is JSON and every field says when it was measured" "$r" "all('measured_at' in v for k,v in d.items() if isinstance(v,dict)) and len(d)>=5"
want "the pin is behind origin/main by one" "$r" "d['pin']['behind']==1 and d['pin']['fetched'] is True"
want "cron jobs and the invalid count" "$r" "d['cron']['jobs']==4 and d['cron']['invalid']==1"
want "the wake queue length and the oldest line's age" "$r" "d['wakes']['length']==2 and d['wakes']['oldest_age_s']>=100"
want "no address, mail or path leaves" "$r" "not any(x in sys.argv[1] for x in ('192.0.2','example.com','/home/','http',sys.argv[1][:0] or '.yggdrasil/'))"
want "live errands come from herdr" "$r" "d['errands']['live']==2 and d['errands']['rows'][0]['name']=='fix-a'"
want "branches on no remote are named" "$r" "d['unpushed']['branches']==['only-here']"
r="$(run "$T/nowhere" /nonexistent 1)"
want "what cannot be measured says unknown, never 0" "$r" "d['pin']['behind']=='unknown' and d['errands']['live']=='unknown' and d['pin']['fetched'] is False"
printf 'seat-report: %d passed, %d failed\n' "$pass" "$fail"; [ "$fail" -eq 0 ]
