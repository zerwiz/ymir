#!/usr/bin/env bash
# test_candidate_follow.sh — plan 434 step 7: a candidate reaches every machine by itself.
# Three fake machines (heart, b, c), each with its own home, state and pin clone of one fake origin; the road between
# them is a script that runs the verb under that machine's own paths. No real unit, ssh, build or page.
#   1. cutting the candidate marks every other machine over its road; one that cannot be reached is written down and told
#   2. each machine's tick builds once, checks, and sends its row back; a second tick does nothing
#   3. a moved head is built again; a failing head is tried three times, reported, then left alone
#   4. a call on the desk defers the move
#   5. a machine silent for an hour pages once, with the command; an answered one does not
#   6. finished branches waiting two hours outside the candidate are folded into the next one, not before
#   7. the merge clears the marker and the ticks go quiet
set -u
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf 'ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1: $2" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1: $2" ;; *) ok "$1" ;; esac; }
unset YMIR_RUNTIME_BRANCH YMIR_STATE_DIR YMIR_RUNTIME_UNITS YMIR_HOME 2>/dev/null || true

# the origin
g() { git -C "$T/origin" -c user.email=t@t -c user.name=t "$@"; }
git init -q -b main "$T/origin"; printf 'm\n' >"$T/origin/m.txt"; g add -A; g commit -qm one
g checkout -qb cand; printf 'c\n' >"$T/origin/c.txt"; g add -A; g commit -qm cand; g checkout -q main

# the machines
mkdir -p "$T/bin"
for m in heart b c; do
  mkdir -p "$T/$m/home/state" "$T/$m/home/hodd/data" "$T/$m/home/config"
  git clone -q "$T/origin" "$T/$m/pin"
  printf '{"hosts":{"heart":{},"b":{},"c":{}}}\n' >"$T/$m/home/hodd/data/fleet.json"
done
# the road: runs the verb of the named machine's pin code under that machine's home, or refuses for the unreachable one
cat >"$T/bin/road" <<S
#!/usr/bin/env bash
host="\$1"; rel="\$2"; shift 2
[ "\$host" != c ] || [ -e "$T/c-reachable" ] || { echo "ssh: connect to host c: no route" >&2; exit 255; }
exec env HOME="$T/\$host/home" YMIR_HOME="$T/\$host/home" YMIR_RUNTIME_DIR="$T/\$host/pin" YMIR_FLEET_REGISTRY="$T/\$host/home/hodd/data/fleet.json" \\
  YMIR_CANDIDATE_REMOTE="$T/bin/road" YMIR_CANDIDATE_NOTIFY="$T/bin/notify" YMIR_CANDIDATE_ARM_SEND="$T/bin/arm-send" \\
  YMIR_CANDIDATE_DEPLOY="$T/bin/deploy" YMIR_CANDIDATE_CHECK="$T/bin/check" YMIR_CANDIDATE_INCALL="$T/bin/incall" \\
  YMIR_APP_REGISTRY="$T/app-repos.yaml" YMIR_APPS_HOME="$T/\$host/home/apps" YMIR_CANDIDATE_APP_UPDATE="$T/bin/app-update" \\
  YMIR_FAKE_HOST="\$host" YMIR_CANDIDATE_ME="\$host" bash "$REPO/\$rel" "\$@"
S
cat >"$T/bin/notify" <<S
#!/usr/bin/env bash
[ ! -e "$T/notify-fails" ] || exit 1
printf '%s\n' "\$*" >> "$T/paged"
S
printf '#!/usr/bin/env bash\nprintf "%%s | %%s\\n" "$1" "$2" >> "%s"\n' "$T/told" >"$T/bin/arm-send"
# deploy: moves this machine's pin to origin's candidate branch, counts, and can be made to fail
cat >"$T/bin/deploy" <<S
#!/usr/bin/env bash
echo "\$YMIR_FAKE_HOST" >> "$T/deploys"
[ ! -e "$T/deploy-fails-\$YMIR_FAKE_HOST" ] || { echo "release did not prove"; exit 1; }
git -C "\$YMIR_RUNTIME_DIR" fetch -q origin && git -C "\$YMIR_RUNTIME_DIR" reset -q --hard origin/cand; echo deployed
S
cat >"$T/bin/check" <<S
#!/usr/bin/env bash
echo checked
[ ! -e "$T/check-fails" ] || { echo "token checks red"; exit 1; }
exit 0
S
printf '#!/usr/bin/env bash\n[ -e "%s" ] && echo "a call"\nexit 0\n' "$T/in-call" >"$T/bin/incall"
cat >"$T/bin/app-update" <<S
#!/usr/bin/env bash
echo "\$YMIR_FAKE_HOST \$1 \$2" >> "$T/app-updates"
[ ! -e "$T/app-update-fails-\$YMIR_FAKE_HOST" ] || { echo "app build failed"; exit 1; }
echo "updated \$1 at \$2"
S
cat >"$T/app-repos.yaml" <<'YAML'
- id: toy
  name: Toy
  repo: apps/toy-factory
  posture: direct-PR
  git: { host: github.com, owner: zerwiz, repo: toy, remote: origin, default_branch: main, auth: gh }
  home: toy
  kind: electron
  contract: 1
YAML
chmod +x "$T/bin/"*; : >"$T/deploys"; : >"$T/app-updates"

# run a verb as a machine
as() { local m="$1"; shift; "$T/bin/road" "$m" "$1" "${@:2}" 2>&1; }
CF=bin/engine/candidate-follow.sh; RC=bin/engine/runtime-candidate.sh
mark() { printf '%s/%s/home/state/runtime-candidate' "$T" "$1"; }
ledger="$T/heart/home/state/runtime-candidate.fleet"
deploys() { grep -c "^$1\$" "$T/deploys"; }

# 1 · cutting the candidate
as heart $RC enrol cand --plan 434 --by tester --from heart >/dev/null
[ -e "$(mark heart)" ] && ok "the cutter marks itself first" || bad "heart not marked"
out=$(as heart $CF enrol-fleet cand --plan 434)
[ -e "$(mark b)" ] && grep -qx 'from=heart' "$(mark b)" && grep -qx 'plan=434' "$(mark b)" && ok "b is marked over its road, with who cut it" || bad "b: $out"
[ ! -e "$(mark c)" ] && ok "the machine that cannot be reached is not marked" || bad "c marked"
has "it is named" "$out" "not-enrolled	c"
grep -q "^c | candidate cand: your machine could not be marked.*enrol cand --plan 434 --from heart" "$T/told" && ok "its arm holder is handed the by-hand line" || bad "told: $(cat "$T/told" 2>/dev/null)"
grep -q "	b	enrolled	" "$ledger" && grep -q "	c	not-enrolled	" "$ledger" && ok "the ledger says who was marked" || bad "ledger: $(cat "$ledger")"

# 2 · each machine's loop
out=$(as b $CF tick); rc=$?
[ "$rc" = 0 ] && [ "$(deploys b)" = 1 ] && has "b builds, flips and checks once" "$out" "ok	cand at " || bad "b tick rc=$rc $out"
has "and sends its row" "$out" "row	sent to heart"
grep -q "	b	row-ok	" "$ledger" && ok "the cutter's ledger holds b's row" || bad "no row: $(cat "$ledger")"
python3 - "$T/heart/home/state/runtime-candidate.rows/cand/b.json" <<'PY' && ok "the row is candidate-table JSON" || bad "row JSON shape"
import json, sys
r = json.load(open(sys.argv[1]))
assert r["machine"] == "b" and r["state"] == "ok" and r["head"] and r["release"]
for k in ("units", "eir", "contracts", "tests", "apps_check", "apps"):
    assert k in r, k
PY
[ "$(git -C "$T/b/pin" rev-parse HEAD)" = "$(g rev-parse cand)" ] && ok "b's pin stands on the candidate" || bad "b pin"
out=$(as b $CF tick); [ "$(deploys b)" = 1 ] && has "a second tick builds nothing" "$out" "row sent" || bad "second tick built: $out"
out=$(as heart $CF tick)
[ "$(deploys heart)" = 1 ] && ok "the heart follows its own marker too" || bad "heart did not build: $out"
grep -q "	heart	row-ok	" "$ledger" && ok "and its row lands in its own ledger" || bad "heart row"
has "Saga's head shows the rows" "$(as heart $RC head)" "fleet rows: 2 of 3 ok"

# 3 · the head moves; a failing head
g checkout -q cand; printf 'd\n' >"$T/origin/d.txt"; g add -A; g commit -qm more; g checkout -q main
as b $CF tick >/dev/null; [ "$(deploys b)" = 2 ] && ok "a moved head is built again" || bad "moved head: $(deploys b)"
g checkout -q cand; printf 'e\n' >"$T/origin/e.txt"; g add -A; g commit -qm worse; g checkout -q main
: >"$T/deploy-fails-b"; : >"$T/told"
for i in 1 2 3 4 5; do out=$(as b $CF tick); done
[ "$(deploys b)" = 5 ] && ok "a failing head is tried three times, then left alone" || bad "tries: $(deploys b)"
has "and says so" "$out" "failed three times"
grep -q "	b	row-FAIL	" "$ledger" && ok "its FAIL row reached the cutter" || bad "no FAIL row"
[ "$(grep -c '^heart | candidate cand FAILED on b' "$T/told")" = 1 ] && ok "the cutter's arm holder hears it once" || bad "told: $(cat "$T/told")"
rm -f "$T/deploy-fails-b"
g checkout -q cand; printf 'f\n' >"$T/origin/f.txt"; g add -A; g commit -qm fixed; g checkout -q main
as b $CF tick >/dev/null; grep -q "	b	row-ok	" "$ledger" && [ "$(deploys b)" = 6 ] && ok "a head that moves is tried afresh" || bad "no recovery"

# 3b · red checks: the row has state FAIL and a red check cell the table reads
: >"$T/check-fails"
g checkout -q cand; printf 'h\n' >"$T/origin/h.txt"; g add -A; g commit -qm redchecks; g checkout -q main
for i in 1 2 3 4 5; do out=$(as b $CF tick); done
has "a red check fails the tick" "$out" "failed three times"
python3 - "$T/heart/home/state/runtime-candidate.rows/cand/b.json" <<'PY' && ok "the failed row carries FAIL state and a red check cell" || bad "failed checks row still green/n-a"
import json, sys
r = json.load(open(sys.argv[1]))
assert r["state"] == "FAIL", r
assert str(r.get("tests", "")).startswith("FAIL"), r
assert str(r.get("apps_check", "")).startswith("FAIL"), r
assert str(r.get("eir", "")).startswith("FAIL"), r
PY
python3 "$REPO/bin/forge/candidate-table.py" --head "$(g rev-parse cand)" --expect b \
  "$T/heart/home/state/runtime-candidate.rows/cand/b.json" >"$T/table.out"; rc=$?
[ "$rc" = 1 ] && grep -q 'state is `FAIL`' "$T/table.out" && ok "candidate-table refuses that failed row" || bad "table rc=$rc: $(cat "$T/table.out")"
rm -f "$T/check-fails"
g checkout -q cand; printf 'i\n' >"$T/origin/i.txt"; g add -A; g commit -qm greenagain; g checkout -q main
as b $CF tick >/dev/null; grep -q "	b	row-ok	" "$ledger" && ok "the next green head recovers" || bad "no recovery after red checks"

# 4 · a call on the desk
g checkout -q cand; printf 'g\n' >"$T/origin/g.txt"; g add -A; g commit -qm call; g checkout -q main
: >"$T/in-call"; before=$(deploys b)
out=$(as b $CF tick); [ "$(deploys b)" = "$before" ] && has "a call defers the move" "$out" "deferred" || bad "built under a call: $out"
rm -f "$T/in-call"; as b $CF tick >/dev/null; [ "$(deploys b)" = $((before + 1)) ] && ok "and it moves when the call ends" || bad "not resumed"

# 5 · a silent machine
: >"$T/paged"
out=$(as heart $CF watch); [ ! -s "$T/paged" ] && ok "inside the hour nobody is paged" || bad "paged early: $(cat "$T/paged")"
sed -i 's/^[^	]*	\(cand	c	not-enrolled\)/2000-01-01T00:00:00Z	\1/' "$ledger"
: >"$T/notify-fails"
out=$(as heart $CF watch); has "a failed page is reported, not swallowed" "$out" "page-not-delivered"
grep -q "	c	silent	" "$ledger" && bad "a failed page marked the machine silent" || ok "a failed page does not mark the machine silent"
rm -f "$T/notify-fails"
as heart $CF watch >/dev/null
[ "$(grep -c 'c has not answered the candidate cand' "$T/paged")" = 1 ] && grep -q 'runtime-candidate-silent:c:cand' "$T/paged" && ok "a machine silent for an hour pages with its key" || bad "paged: $(cat "$T/paged")"
grep -q 'candidate-follow.sh tick' "$T/paged" && grep -q 'enrol cand --plan 434 --from heart' "$T/paged" && ok "the page carries the one command" || bad "no command"
as heart $CF watch >/dev/null; [ "$(grep -c 'has not answered' "$T/paged")" = 1 ] && ok "and is said once" || bad "paged twice"
hasnt "an answered machine is never paged" "$(cat "$T/paged")" "b has not answered"
: >"$T/c-reachable"; as heart $RC enrol cand --plan 434 --from heart >/dev/null
out=$(as heart $CF enrol-fleet cand --plan 434); has "a machine that comes back is marked at the next cut" "$out" "enrolled	c"
as c $CF tick >/dev/null; grep -q "	c	row-ok	" "$ledger" && ok "and answers by itself" || bad "c did not answer"

# 6 · the fold
cat >"$T/bin/gather" <<S
#!/usr/bin/env bash
if [ "\$1" = --list-finished ]; then
  printf 'finished[2]{id,branch,acclaim}:\n  "fa","eindri/fa","one"\n  "fb","eindri/fb","two"\n'; exit 0
fi
echo "\$*" >> "$T/gathered"
[ ! -e "$T/gather-fails" ] || exit 1
echo gathered
S
chmod +x "$T/bin/gather"
mkdir -p "$T/heart/gstate"; : >"$T/gathered"
export YMIR_CANDIDATE_GATHER="$T/bin/gather" GATHER_STATE="$T/heart/gstate"
printf 'done: x, not pushed\n' >"$T/heart/gstate/fa.status"; printf 'done: y, not pushed\n' >"$T/heart/gstate/fb.status"
out=$(as heart $CF fold); [ ! -s "$T/gathered" ] && has "branches under two hours old wait" "$out" "none waited" || bad "folded early: $out"
touch -d '3 hours ago' "$T/heart/gstate/fa.status"
out=$(as heart $CF fold --dry-run); [ ! -s "$T/gathered" ] && has "a dry run says what it would fold" "$out" "fa,fb" || bad "dry: $out"
as heart $CF fold >/dev/null
grep -qx 'fa fb --candidate --plan 434' "$T/gathered" && ok "one waited three hours: all finished branches go into the next candidate" || bad "gathered: $(cat "$T/gathered")"
: >"$T/gather-fails"; : >"$T/gathered"; : >"$T/paged"; rm -f "$T/heart/home/state/runtime-candidate.fold"
as heart $CF fold >/dev/null; [ "$(wc -l <"$T/gathered")" = 1 ] && grep -q 'runtime-candidate-fold' "$T/paged" && ok "a failed fold pages" || bad "fail: $(cat "$T/paged")"
out=$(as heart $CF fold); [ "$(wc -l <"$T/gathered")" = 1 ] && has "and the same set is not retried for six hours" "$out" "not tried again" || bad "retried: $out"
g branch -q eindri/fa cand; g branch -q eindri/fb cand
! git -C "$T/heart/pin" show-ref --verify --quiet refs/remotes/origin/eindri/fa \
  && ok "the pin does not carry the finished ref before fold" || bad "test pre-fetched the ref"
rm -f "$T/heart/home/state/runtime-candidate.fold" "$T/gather-fails"; : >"$T/gathered"
out=$(as heart $CF fold); [ ! -s "$T/gathered" ] && ok "branches already in the candidate are not folded again" || bad "refolded: $out"
unset YMIR_CANDIDATE_GATHER GATHER_STATE

# 7 · the merge
g merge -q --no-ff -m land cand
as b $CF tick >/dev/null; as heart $CF tick >/dev/null
[ ! -e "$(mark b)" ] && [ ! -e "$(mark heart)" ] && ok "after the merge each tick clears its marker" || bad "marker left"
before=$(deploys b); out=$(as b $CF tick); [ "$(deploys b)" = "$before" ] && has "and with no marker the tick returns at once" "$out" "no candidate marker" || bad "built after merge"
: >"$T/paged"; sed -i 's/^[^	]*	/2000-01-01T00:00:00Z	/' "$ledger"; as heart $CF watch >/dev/null
[ ! -s "$T/paged" ] && ok "a finished candidate's ledger pages nobody" || bad "paged after merge"

# 8 · an app candidate enrols the fleet and each tick updates that app with --ref
git init -q -b main "$T/app-origin"
git -C "$T/app-origin" -c user.email=t@t -c user.name=t commit -q --allow-empty -m app-main
git -C "$T/app-origin" checkout -qb appcand
printf 'app\n' >"$T/app-origin/toy.txt"; git -C "$T/app-origin" add toy.txt
git -C "$T/app-origin" -c user.email=t@t -c user.name=t commit -qm app-cand
git -C "$T/app-origin" checkout -q main
for m in b c; do
  mkdir -p "$T/$m/home/apps/toy"
  git clone -q "$T/app-origin" "$T/$m/home/apps/toy/repo"
done
head=$(g rev-parse cand)
as heart $RC enrol appcand --app toy --head "$head" --plan 434 --by tester --from heart >/dev/null
[ -e "$(mark heart)" ] && grep -qx 'app=toy' "$(mark heart)" && grep -qx 'repo=zerwiz/toy' "$(mark heart)" \
  && ok "the cutter marks its app candidate with repo=owner/repo" || bad "heart app marker: $(cat "$(mark heart)" 2>/dev/null)"
out=$(as heart $CF enrol-fleet appcand --app toy --head "$head" --plan 434)
[ -e "$(mark b)" ] && grep -qx 'app=toy' "$(mark b)" && grep -qx 'from=heart' "$(mark b)" \
  && grep -qx 'repo=zerwiz/toy' "$(mark b)" && ok "an app candidate is marked over the road with its app and repo" || bad "app b: $out $(cat "$(mark b)" 2>/dev/null)"
: >"$T/app-updates"
out=$(as b $CF tick); rc=$?
[ "$rc" = 0 ] && grep -qx 'b toy appcand' "$T/app-updates" && has "b updates the app at the candidate ref" "$out" "ok	appcand at " || bad "app tick rc=$rc $out: $(cat "$T/app-updates")"
python3 - "$T/heart/home/state/runtime-candidate.rows/appcand/b.json" <<'PY' && ok "the app row carries the app column" || bad "app row JSON"
import json, sys
r = json.load(open(sys.argv[1]))
assert r["machine"] == "b" and r["apps"].get("toy") == "pass" and r["app"] == "toy"
PY
[ "$(cat "$T/heart/home/state/runtime-candidate.fleet" | grep -c "	appcand	b	row-ok	")" = 1 ] && ok "the app row reaches the cutter" || bad "no app row"
# the merge door clears an app marker only for the repo its registry names
as heart $RC landed appcand --repo apps/toy-factory >/dev/null
[ -e "$(mark heart)" ] && ok "a landed notice for the folder path does not clear the app marker" || bad "landed with apps/<dir> cleared it"
as heart $RC landed appcand --repo zerwiz/toy >/dev/null
[ ! -e "$(mark heart)" ] && ok "the merge door for owner/repo clears the app marker" || bad "landed for owner/repo left the marker"

printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
