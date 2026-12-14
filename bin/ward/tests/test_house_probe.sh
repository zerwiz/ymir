#!/usr/bin/env bash
# test_house_probe.sh — plan 337: the probe finds a full btrfs, a stray stack, a DNS-broken and a duplicate
# container; the rules judge them; mend restarts only an owned one; reap removes only a marked, old, exited one.
# A fake docker and fixture disk numbers: no real container is read or touched.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
PROBE="$ROOT/bin/ward/house_probe.py"; MEND="$ROOT/bin/ward/house-mend.py"
pass=0; fail=0
ok() { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n       %s\n' "$1" "${2-}"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "$2" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1" "$2" ;; *) ok "$1" ;; esac; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home/ymirhome" GARMR_STATE_DIR="$T/state" GARMR_CONFIG="$T/guardian.yaml"
mkdir -p "$HOME" "$YMIR_HOME" "$T/state"
printf 'house:\n  dead_pile_max: 2\n  error_loop_min: 3\n' >"$T/guardian.yaml"
export HOUSE_MEND_WAIT=0 FAKE="$T"
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/desk"; chmod +x "$T/desk"; export YMIR_IN_CALL="$T/desk"

row() { # name status health labels-json image network finished
  printf '{"name":"/%s","status":"%s","health":"%s","labels":%s,"image":"%s","network":"%s","finished":"%s"}\n' "$@"
}
OWN='{"com.docker.compose.project":"shop"}'
{
  row db1 running unhealthy "$OWN" postgres:16 shop_default 0001-01-01T00:00:00Z
  row db2 running "" '{"com.docker.compose.project":"other","com.docker.compose.project.working_dir":"/x/.yggdrasil/m/y"}' docker.io/library/postgres:15 other_default 0001-01-01T00:00:00Z
  row api running "" "$OWN" shop/api:1 shop_default 0001-01-01T00:00:00Z
  row lone running unhealthy '{}' alpine:3 bridge 0001-01-01T00:00:00Z
  row bot-old exited "" '{"runtime.managed":"true"}' vexa/bot:1 bridge 2020-01-01T00:00:00Z
  row bot-new exited "" '{"ymir.reap":"true"}' vexa/bot:1 bridge 2999-01-01T00:00:00Z
  row kept-old exited "" '{}' alpine:3 bridge 2020-01-01T00:00:00Z
  row gone dead "" "$OWN" shop/api:1 shop_default 2020-01-01T00:00:00Z
  row w1 running "" "$OWN" shop/flows:1 shop_default 0001-01-01T00:00:00Z
  row w2 running "" "$OWN" shop/flows:1 shop_default 0001-01-01T00:00:00Z
} >"$T/inspect.jsonl"

cat >"$T/docker" <<'SH'
#!/usr/bin/env bash
case "$1" in
  ps) seq 1 10 ;;
  inspect) cat "$FAKE/inspect.jsonl" ;;
  exec) if [ "$2" = api ]; then echo 'nameserver 192.0.2.1'; else echo 'nameserver 127.0.0.11'; fi ;;
  logs) if [ "${!#}" = db1 ]; then for i in 1 2 3 4; do echo "2026-01-01T00:00:0$i MISCONF error: unable to persist" >&2; done; fi ;;
  restart|rm) echo "$*" >>"$FAKE/acts" ;;
esac
SH
chmod +x "$T/docker"; export YMIR_DOCKER="$T/docker"

# ── the disk ──
cat >"$T/btrfs" <<'B'
Overall:
    Device size:                 1000000000000
    Device unallocated:                1048576
Metadata,DUP: Size:10737418240, Used:10415295692 (97.00%)
B
out="$(HOUSE_PROBE_FREE_GIB=9 HOUSE_PROBE_BTRFS_FILE="$T/btrfs" python3 "$PROBE" --only disk)"; rc=$?
[ "$rc" = 1 ] && ok "a full disk exits 1" || bad "a full disk exits 1" "rc=$rc $out"
has "df under the stop line is HIGH" "$out" '"disk_low","HIGH"'
has "btrfs with nothing to allocate is CRITICAL" "$out" '"disk_alloc","CRITICAL"'
out="$(HOUSE_PROBE_FREE_GIB=70 HOUSE_PROBE_BTRFS_FILE="" python3 "$PROBE" --only disk)"
has "df under the warn line is MEDIUM" "$out" '"disk_low","MEDIUM"'
out="$(HOUSE_PROBE_FREE_GIB=500 HOUSE_PROBE_BTRFS_FILE="" python3 "$PROBE" --only disk)"; rc=$?
[ "$rc" = 0 ] && ok "a healthy disk finds nothing" || bad "a healthy disk finds nothing" "$out"

# ── the containers ──
out="$(python3 "$PROBE" --only containers)"
has "an unhealthy container" "$out" '"container_unhealthy","HIGH","db1"'
has "a container with the host resolver" "$out" '"container_dns","HIGH","api"'
has "a stack raised from a worktree" "$out" '"container_stray","MEDIUM","db2"'
has "two Postgres" "$out" '"container_duplicate","MEDIUM","postgres","db1, db2"'
hasnt "two services of one compose project are not a duplicate" "$out" '"flows"'
has "a repeating error" "$out" '"container_error_loop","HIGH","db1"'
has "an unowned running container" "$out" '"container_unowned","INFO","lone"'
has "a pile of stopped containers" "$out" '"container_dead_pile"'
hasnt "the right resolver is not a finding" "$out" '"container_dns","HIGH","db1"'
grep -q 'Env' <<<"$(grep -n 'INSPECT = ' -A4 "$PROBE")" && bad "inspect asks for no environment" || ok "inspect asks for no environment"
out="$(YMIR_DOCKER="$T/absent" python3 "$PROBE" --only containers 2>&1)"
has "no docker is named unmeasured, not healthy by silence" "$out" "unmeasured"

# ── mend ──
out="$(python3 "$MEND" mend --dry-run)"
has "dry-run names the restart" "$out" "would restart db1"
[ -e "$T/acts" ] && bad "dry-run acts on nothing" "$(cat "$T/acts")" || ok "dry-run acts on nothing"
printf '#!/usr/bin/env bash\necho zoom\n' >"$T/desk"
out="$(python3 "$MEND" mend)"
has "a live call restarts nothing" "$out" "in a call"
printf '#!/usr/bin/env bash\nexit 0\n' >"$T/desk"
python3 "$MEND" mend >"$T/mend.out"; acts="$(cat "$T/acts")"
has "an owned unhealthy container is restarted" "$acts" "restart db1"
has "an owned DNS-broken one too" "$acts" "restart api"
hasnt "an unowned one is never touched" "$acts" "lone"
has "an owned dead one is released" "$acts" "rm -f gone"
has "a restart that did not mend is recorded for the hound" "$(cat "$T/state/mend.jsonl")" '"mend_failed"'
: >"$T/acts"; python3 "$MEND" mend >/dev/null
hasnt "once an hour, no more" "$(cat "$T/acts")" "restart"

# ── reap ──
: >"$T/acts"; out="$(python3 "$MEND" reap --dry-run)"
has "reap names the marked old bot" "$out" "would reap bot-old"
hasnt "never an unmarked container" "$out" "kept-old"
hasnt "never a young one" "$out" "bot-new"
python3 "$MEND" reap >/dev/null
[ "$(cat "$T/acts")" = "rm bot-old" ] && ok "reap removes exactly that, without volumes" || bad "reap removes exactly that" "$(cat "$T/acts")"

# ── the hound says each finding once, and again after it comes back ──
out="$(cd "$ROOT/bin/ward/garmr" && python3 - <<'PY'
import hound
said = []
state = [[{"kind": "container_dns", "target": "api"}], [{"kind": "container_dns", "target": "api"}], [],
         [{"kind": "container_dns", "target": "api"}]]
pulse = hound.Pulse(lambda rows: said.extend(rows), "/nonexistent", house=lambda: state.pop(0))
for _ in range(4):
    pulse.watch_house()
print("said", len(said))
PY
)"
has "the hound says it once while it stands" "$out" "said 2"

printf 'house-probe: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
