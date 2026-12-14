#!/usr/bin/env bash
# test_freshness.sh — the freshness ward's proof, on a planted home with a faked clock (plan 426 §4).
#
# Asserted: a stamp past its interval reads STALE and the check exits 1; a duty with no stamp reads NEVER; a stamp
# inside its interval is quiet (exit 0); an unknown interval reads UNKNOWN and never fails; another role's duty is SKIP;
# an installed timer that is switched off reads STALE or NEVER by its last trigger, and only a unit not installed is SKIP;
# a timer's last trigger and an ISO time in a JSON stamp are read; `cron --apply` writes the safe duty's row into one
# marked block, keeps a row already on the schedule, and stays one block when run again; removing that row names the
# duty as unscheduled at once and reads STALE within one interval; `--derive` keeps a declared mend, adds a new door
# as `ask`, reads a timer's interval and drops a duty whose script is gone; the trouble panel carries it as one row.
set -u
HERE="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(CDPATH='' cd -- "$HERE/../../.." && pwd)"
FRESH="$ROOT/bin/ward/freshness.sh"
TROUBLE="$ROOT/bin/ward/trouble.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

H="$T/home"; S="$H/state"; mkdir -p "$H/config" "$H/hodd/config" "$S/nid" "$T/bin" "$T/units"
now=1800000000
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
export YMIR_HOME="$H" YMIR_STATE_DIR="$S" FRESHNESS_NOW="$now" FRESHNESS_ROLES="dev" FRESHNESS_HOST="seat1" \
       FRESHNESS_UNIT_DIR="$T/units" PATH="$T/bin:$PATH"

# a stand-in systemctl: one active timer that fired 3 minutes ago; two installed but switched off (one fired a day
# ago, one never fired); every other unit is not installed
cat > "$T/bin/systemctl" <<X
#!/usr/bin/env bash
case "\$*" in
  *tick.timer*) printf 'LoadState=loaded\nActiveState=active\nLastTriggerUSec=@%s\n' "$((now - 180))" ;;
  *off.timer*) printf 'LoadState=loaded\nActiveState=inactive\nLastTriggerUSec=@%s\n' "$((now - 86400))" ;;
  *offnever.timer*) printf 'LoadState=loaded\nActiveState=inactive\nLastTriggerUSec=n/a\n' ;;
  *) printf 'LoadState=not-found\nActiveState=inactive\n' ;;
esac
X
chmod +x "$T/bin/systemctl"
printf '[Timer]\nOnBootSec=1min\nOnUnitActiveSec=5min\n' > "$T/units/tick.timer"

printf '{"ts": %s}\n' "$((now - 7200))" > "$S/nid/old.json"     # two hours old, interval 15m → STALE
printf '{"ts": %s}\n' "$((now - 300))" > "$S/nid/new.json"      # five minutes old → fresh
printf '{"at": "%s"}\n' "$(iso $((now - 600)))" > "$S/seat1.json"  # ISO time, {host} in the path
cat > "$S/cron.log" <<X
$(iso $((now - 240))) cron run: bin/ward/contracts.sh check
$(iso $((now - 240))) cron done rc=0 1s seat=seat1: bin/ward/contracts.sh check
$(iso $((now - 120))) cron run: bin/time/nornir-job-eindri-liveness.sh
X
cat > "$H/config/cron.yaml" <<'X'
# the planted schedule
@dev @every:5 bin/time/nornir-job-eindri-liveness.sh
@heart 06:00 bin/time/nornir-job-observer.sh
X
cat > "$H/hodd/config/duties.yaml" <<'X'
version: 1
duties:
  - { name: old,       door: bin/ward/contracts.sh run, interval: 15m, stamp: "json:state/nid/old.json#ts", mend: ask }
  - { name: new,       door: bin/ward/contracts.sh run, interval: 15m, stamp: "json:state/nid/new.json#ts", mend: ask }
  - { name: hostiso,   door: bin/ward/contracts.sh run, interval: 1h,  stamp: "json:state/{host}.json#at", mend: ask }
  - { name: missing,   door: bin/ward/contracts.sh run, interval: 1h,  stamp: "file:state/nowhere/*.json", mend: ask }
  - { name: unsure,    door: bin/ward/contracts.sh run, interval: unknown, stamp: "file:state/cron.log", mend: ask }
  - { name: theirs,    door: bin/time/nornir-job-observer.sh, interval: 1d, stamp: cron, mend: ask, roles: [heart] }
  - { name: tick,      door: systemctl --user start tick.service, interval: 5m, stamp: "unit:tick.timer", mend: safe }
  - { name: liveness,  door: bin/time/nornir-job-eindri-liveness.sh, interval: 5m, stamp: cron, mend: safe, roles: [dev] }
  - { name: contracts, door: bin/ward/contracts.sh check, interval: 30m, stamp: cron, mend: safe, schedule: "@every:30" }
X

state_of() { printf '%s\n' "$1" | awk -v d="$2" '$1 == d { print $2 }'; }

# ── 1. check: STALE, NEVER, fresh, UNKNOWN, SKIP ─────────────────────────────────────────────────
out="$(bash "$FRESH" check 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a stale duty makes the check exit 1" || no "check exit $rc (want 1): $out"
[ "$(state_of "$out" old)" = STALE ] && ok "a stamp past its interval reads STALE" || no "old: $(state_of "$out" old)"
has "$out" "STALE: old — last ran 2h ago, its interval is 15m — run: bin/ward/contracts.sh run" \
  && ok "the stale line names the age, the interval and the door" || no "stale line: $out"
[ "$(state_of "$out" missing)" = NEVER ] && ok "a duty with no stamp reads NEVER" || no "missing: $(state_of "$out" missing)"
[ "$(state_of "$out" new)" = fresh ] && ok "a stamp inside its interval is fresh" || no "new: $(state_of "$out" new)"
[ "$(state_of "$out" hostiso)" = fresh ] && ok "an ISO time under {host} is read" || no "hostiso: $(state_of "$out" hostiso)"
[ "$(state_of "$out" unsure)" = UNKNOWN ] && ok "an unknown interval reads UNKNOWN, never a guess" || no "unsure: $(state_of "$out" unsure)"
[ "$(state_of "$out" theirs)" = SKIP ] && ok "another role's duty is SKIP" || no "theirs: $(state_of "$out" theirs)"
[ "$(state_of "$out" tick)" = fresh ] && ok "a timer's last trigger is its stamp" || no "tick: $(state_of "$out" tick)"
[ "$(state_of "$out" contracts)" = fresh ] && ok "the clock's log is a cron duty's stamp" || no "contracts: $(state_of "$out" contracts)"

# ── 1b. a timer switched off is judged, never SKIP; only a unit not installed here is SKIP ─────────
cp "$H/hodd/config/duties.yaml" "$T/before-1b.yaml"
cat > "$H/hodd/config/duties.yaml" <<'X'
version: 1
duties:
  - { name: switched, door: systemctl --user start off.service, interval: 5m, stamp: "unit:off.timer", mend: safe }
  - { name: offnever, door: systemctl --user start offnever.service, interval: 5m, stamp: "unit:offnever.timer", mend: safe }
  - { name: absent,   door: systemctl --user start absent.service, interval: 5m, stamp: "unit:absent.timer", mend: safe }
X
out="$(bash "$FRESH" check 2>&1)"; rc=$?
[ "$(state_of "$out" switched)" = STALE ] && [ "$rc" = 1 ] \
  && ok "an installed timer switched off, last fired a day ago, reads STALE and exits 1" || no "switched rc=$rc: $out"
has "$out" "off.timer is installed but not active here (systemctl --user enable --now off.timer)" \
  && ok "the stale line names the switched-off timer and how to switch it on" || no "off note: $out"
[ "$(state_of "$out" offnever)" = NEVER ] && ok "an installed timer switched off that never fired reads NEVER" \
  || no "offnever: $(state_of "$out" offnever)"
[ "$(state_of "$out" absent)" = SKIP ] && ok "a timer not installed here stays SKIP" || no "absent: $(state_of "$out" absent)"
cp "$T/before-1b.yaml" "$H/hodd/config/duties.yaml"

# ── 2. quiet when every duty is inside its interval ──────────────────────────────────────────────
cp "$H/hodd/config/duties.yaml" "$T/full.yaml"
grep -vE 'name: (old|missing),' "$T/full.yaml" > "$H/hodd/config/duties.yaml"
out="$(bash "$FRESH" check 2>&1)"; rc=$?
[ "$rc" = 0 ] && ! has "$out" "STALE:" && ok "inside every interval the check is quiet (exit 0)" || no "quiet check rc=$rc: $out"
json="$(bash "$FRESH" check --json)"
[ "$(printf '%s' "$json" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["stale"]))')" = 0 ] \
  && ok "--json carries an empty stale list" || no "json: $json"

# ── 3. the clock owns the safe ones: cron --apply, and removing the row ──────────────────────────
out="$(bash "$FRESH" cron 2>&1)"
has "$out" "row: @every:30 bin/ward/contracts.sh check" && ok "cron prints the safe duty's row" || no "cron plan: $out"
has "$out" "kept: liveness" && ok "a safe duty already on the schedule is kept, not doubled" || no "kept: $out"
! grep -q 'contracts.sh check' "$H/config/cron.yaml" && ok "without --apply nothing is written" || no "cron wrote without --apply"
bash "$FRESH" cron --apply >/dev/null; bash "$FRESH" cron --apply >/dev/null
[ "$(grep -c '^@every:30 bin/ward/contracts.sh check$' "$H/config/cron.yaml")" = 1 ] \
  && [ "$(grep -c '^# >>> freshness ward' "$H/config/cron.yaml")" = 1 ] \
  && ok "--apply writes the row once, in one marked block, run twice" || no "block: $(cat "$H/config/cron.yaml")"
grep -q '^@heart 06:00 bin/time/nornir-job-observer.sh$' "$H/config/cron.yaml" \
  && ok "the rows outside the block are untouched" || no "the schedule lost a row"
out="$(bash "$FRESH" check 2>&1)"
[ "$(state_of "$out" contracts)" = fresh ] && ! has "$out" "no Nornir row" && ok "scheduled and fresh: quiet" || no "scheduled: $out"

# remove the row: the scheduler stops writing `cron run` lines, so the stamp ages
sed -i '/^@every:30 bin\/ward\/contracts.sh check$/d' "$H/config/cron.yaml"
out="$(FRESHNESS_NOW=$((now + 60)) bash "$FRESH" check --json)"
printf '%s' "$out" | grep -q 'the safe duty has no Nornir row' && ok "a removed row is named at once" || no "unscheduled: $out"
out="$(FRESHNESS_NOW=$((now - 240 + 1800 + 180 + 1)) bash "$FRESH" check 2>&1)"; rc=$?
[ "$(state_of "$out" contracts)" = STALE ] && [ "$rc" = 1 ] && has "$out" "it has no Nornir row" \
  && ok "a removed safe row reads STALE within one interval" || no "after removal rc=$rc: $out"
bash "$FRESH" cron --apply >/dev/null
grep -q '^@every:30 bin/ward/contracts.sh check$' "$H/config/cron.yaml" && ok "cron --apply puts the row back" || no "row not restored"

# ── 4. derive: the register as the doors stand ───────────────────────────────────────────────────
cat > "$H/hodd/config/duties.yaml" <<'X'
version: 1
duties:
  - { name: liveness, door: bin/time/nornir-job-eindri-liveness.sh, interval: 5m, stamp: cron, mend: safe }
  - { name: gone, door: bin/ward/no-such-door.sh run, interval: 1h, stamp: "file:state/x", mend: safe }
  - { name: kept, door: bin/ward/contracts.sh run, interval: 1h, stamp: "file:state/x", mend: never }
X
out="$(bash "$FRESH" --derive 2>&1)"; rc=$?
doc="$(bash "$FRESH" --derive --json)"
pick() { printf '%s' "$doc" | python3 -c "import json,sys; d={x['name']:x for x in json.load(sys.stdin)['duties']}; print(d.get('$1',{}).get('$2',''))"; }
[ "$rc" = 0 ] && [ "$(pick liveness mend)" = safe ] && ok "derive keeps a declared mend" || no "derive mend: $out"
[ "$(pick observer mend)" = ask ] && [ "$(pick observer interval)" = 1d ] && [ "$(pick observer roles)" = "['heart']" ] \
  && ok "derive adds a new door as ask, with its interval and role" || no "observer: $(pick observer mend) $(pick observer interval) $(pick observer roles)"
[ "$(pick tick interval)" = 5m ] && [ "$(pick tick stamp)" = "unit:tick.timer" ] && ok "derive reads a timer's interval" || no "tick: $doc"
[ "$(pick kept mend)" = never ] && ok "a declared duty with its own stamp stays" || no "kept: $doc"
[ -z "$(pick gone name)" ] && has "$out" "# dropped: gone" && ok "a duty whose script is gone drops out" || no "gone: $out"
printf '%s\n' "$out" | grep -v '^#' | python3 -c 'import sys,yaml; d=yaml.safe_load(sys.stdin); assert d["duties"]' \
  && ok "the derived register is valid YAML" || no "derive yaml"

# ── 5. usage and the trouble row ─────────────────────────────────────────────────────────────────
bash "$FRESH" nope >/dev/null 2>&1; [ $? = 2 ] && ok "an unknown verb is a usage error" || no "unknown verb"
FRESHNESS_REGISTER="$T/none.yaml" bash "$FRESH" check >/dev/null 2>&1; [ $? = 2 ] && ok "no register: exit 2, never a guess" || no "no register"

cp "$T/full.yaml" "$H/hodd/config/duties.yaml"
out="$(TROUBLE_HOST=seat1 bash "$TROUBLE" read --only duties 2>&1)"; rc=$?
[ "$rc" = 1 ] && has "$out" "old last ran 2h ago (every 15m)" && has "$out" "missing never ran" \
  && ok "the trouble panel names the stale duties in one row" || no "trouble red rc=$rc: $out"
grep -vE 'name: (old|missing),' "$T/full.yaml" > "$H/hodd/config/duties.yaml"
out="$(TROUBLE_HOST=seat1 bash "$TROUBLE" read --only duties 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "fresh duties keep the trouble row green" || no "trouble green rc=$rc: $out"
rm -f "$H/hodd/config/duties.yaml"
out="$(TROUBLE_HOST=seat1 bash "$TROUBLE" read --only duties --json 2>&1)"; rc=$?
[ "$rc" = 0 ] && has "$out" '"SKIP"' && ok "no register: the trouble row is SKIP" || no "trouble skip rc=$rc: $out"

bash -n "$FRESH" && bash -n "$0" && python3 -m py_compile "$ROOT/bin/ward/freshness.py" && ok "bash -n and py_compile are clean" || no "syntax"
[ "$fail" = 0 ] && echo "freshness: all passed" || echo "freshness: FAILED"
exit "$fail"
