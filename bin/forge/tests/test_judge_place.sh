#!/usr/bin/env bash
# test_judge_place.sh — several judges, placed by the governor (plan 407).
#
# The keeper seated ONE judge at a time on one machine, with PRs queued behind it (18 on 2026-12-14). This proves:
#   1 · with room on two seats, judges are planned on both, and more than one per seat where the measure carries it;
#   2 · a seat the governor holds gets none; a seat without the memory for one more gets no more;
#   3 · one keeper pass seats a judge for every PR of the queue, each head once, and a second pass seats nothing;
#   4 · a judge on another seat reports home, and only the heart carries the verdict out;
#   5 · a judge that gives no verdict is let go and placed again;
#   6 · a refusal about one PR skips that PR only, and a skipped spine is never called seated;
#   7 · the wire of a judge on another seat is searched while its tree still stands, and the answer is kept on the
#       record for the merge door, which runs after the seat-reap sweep may have reaped that tree.
#
# Hermetic: a throwaway home and state, the fleet measured from a fixture, ssh, gh and the spine replaced by stubs.
# Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | head -8 | sed 's/^/       /'; return 0; }

ME="$(hostname -s)"
mkdir -p "$T/home/state/.reviewed" "$T/home/hodd/data" "$T/home/hodd/identity" "$T/home/config" "$T/bin" "$T/far/state/.reviewed" "$T/far/state/eindri-reports"
export YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" YMIR_FLEET_REGISTRY="$T/fleet.json" YMIR_ROOM_FIXTURE="$T/room.json"
export XDG_STATE_HOME="$T/xdg"
export YMIR_JUDGE_CAP=0   # plan 429 caps the fleet at ONE judge; these proofs are of the governor's placement, so the cap is off until its own section

cat >"$T/fleet.json" <<EOF
{"hosts":{
 "$ME":   {"roles":["heart"],"builders":4,"ssh":"me-road"},
 "seatb": {"roles":["dev"],"builders":4,"ssh":"seatb-road"},
 "hot":   {"roles":["dev"],"builders":4,"ssh":"hot-road"},
 "hand":  {"roles":["hand"],"builders":4,"ssh":"hand-road"}}}
EOF
room_doc() {  # <my load> <my mem MB> <seatb load>
  python3 - "$T/room.json" "$ME" "$1" "$2" "$3" <<'PY'
import json, sys
path, me, my_load, my_mem, b_load = sys.argv[1:6]
def m(load, mem, temp=50):
    return {"cores": 8, "load": {"1m": load, "5m": load, "15m": load}, "temp_c": temp,
            "memory": {"total_mb": 32000, "available_mb": mem, "available_pct": 100.0 * mem / 32000},
            "swap": {"total_mb": 0, "used_pct": 0}, "gpus": [], "agents": {"total": 0, "by_kind": {}}}
json.dump({me: m(float(my_load), float(my_mem)), "seatb": m(float(b_load), 24000),
           "hot": m(0.5, 24000, temp=95), "hand": m(0.0, 24000)}, open(path, "w"))
PY
}
plan() { python3 "$ROOT/bin/forge/judge_place.py" plan --me "$ME" "$@" 2>&1; }

echo "placement: asked of the governor, never a slot count"
room_doc 1 24000 1
out="$(plan)"
n_me=$(grep -cx "$ME" <<<"$out"); n_b=$(grep -cx seatb <<<"$out")
[ "$n_me" -gt 1 ] && [ "$n_b" -gt 1 ] && ok "room on two seats → several judges on each ($n_me here, $n_b on seatb)" || bad "judges on both seats" "$out"
grep -qx hot <<<"$out" && bad "a seat over its heat limit gets no judge" "$out" || ok "a seat over its heat limit gets no judge"
grep -qx hand <<<"$out" && bad "a hand seat is not a judge's seat" "$out" || ok "a hand seat is not a judge's seat"
more_room=$(wc -l <<<"$out")
room_doc 5 24000 1
less="$(plan)"
[ "$(wc -l <<<"$less")" -lt "$more_room" ] && ok "a busier machine gets fewer judges" || bad "the count follows the load" "$out / $less"
room_doc 7 24000 1
grep -qx "$ME" <<<"$(plan)" && bad "a seat over its load gets no judge" "$(plan)" || ok "a seat over its load gets no judge"
room_doc 1 7000 1
[ "$(plan | grep -cx "$ME")" = 1 ] && ok "memory for one judge → one judge" || bad "memory bounds the judges" "$(plan)"
room_doc 1 24000 1
: >"$T/home/state/.reviewed/a.judged"; : >"$T/home/state/.reviewed/b.judged"
[ "$(plan | grep -cx "$ME")" -lt "$n_me" ] && ok "judges just seated are counted before the load shows them" || bad "warming judges" "$(plan)"
rm -f "$T/home/state/.reviewed/"*.judged

echo "the cap (plan 429): one judge at a time"
room_doc 1 24000 1
[ "$(YMIR_JUDGE_CAP=1 plan | wc -l)" = 1 ] && ok "cap 1 → one judge planned though two seats have room" || bad "cap 1 plans one" "$(YMIR_JUDGE_CAP=1 plan)"
[ "$(env -u YMIR_JUDGE_CAP python3 "$ROOT/bin/forge/judge_place.py" plan --me "$ME" 2>&1 | wc -l)" = 1 ] && ok "no setting → the default cap is ONE" || bad "default cap is one"
[ -z "$(YMIR_JUDGE_CAP=1 plan --inflight 1)" ] && ok "a judge already in flight → no second judge planned" || bad "in-flight judge takes the slot" "$(YMIR_JUDGE_CAP=1 plan --inflight 1)"
[ "$(YMIR_JUDGE_CAP=3 plan --inflight 1 | wc -l)" = 2 ] && ok "cap 3 with one in flight → two more" || bad "cap 3 minus in-flight" "$(YMIR_JUDGE_CAP=3 plan --inflight 1)"
: >"$T/home/state/.reviewed/w.judged"
[ -z "$(YMIR_JUDGE_CAP=1 plan)" ] && ok "a judge seated this minute (on any seat) takes the slot" || bad "warming judge takes the slot" "$(YMIR_JUDGE_CAP=1 plan)"
rm -f "$T/home/state/.reviewed/w.judged"

# ── the keeper's pass, the queue, and the far seat ───────────────────────────
HEADS=(); for i in 1 2 3 4; do HEADS[i]=$(printf '%040d' "$i"); done
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  "api user"*) echo operator ;;
  "auth status"*) : ;;
  *"pr list"*) python3 -c 'import json;print(json.dumps([{"number":i,"headRefOid":"%040d"%i,"isDraft":False,"url":"https://github.com/operator/widget/pull/%d"%i} for i in (1,2,3,4)]))' ;;
  *"pr view"*comments*) : ;;
  *) : ;;
esac
GH
# ssh: the far seat is a folder; `remote-seat` answers as the far spine would, the rest runs here in a shell
cat >"$T/bin/ssh" <<'SSH'
#!/usr/bin/env bash
script="${@: -1}"; printf '%s\n' "$*" >>"$FAR/ssh.log"
case "$script" in
  *remote-seat*)
    n="$(grep -oE 'pull/[0-9]+' <<<"$script" | cut -d/ -f2)"; rid="pr-operator--widget-$n-review"
    head=$(printf '%040d' "$n"); j="$FAR/state/.reviewed/$rid.judged"; : >"$j"
    printf 'JUDGE_SEAT {"state":"seated","why":"","head":"%s","report":"%s","status":"%s","judged":"%s","marker":"%s"}\n' \
      "$head" "$FAR/state/eindri-reports/$rid.md" "$FAR/state/$rid.status" "$j" "$FAR/state/.reviewed/m-$n" ;;
  *claim.sh*) echo released ;;
  *"judge-merge.sh wire"*)
    printf 'JUDGE_WIRE %s %s\n' "${WIRE_CODE:-0}" "${WIRE_WHY:-verdict: CLEAN (no worker file planted in the judge tree)}";
    exit "${WIRE_CODE:-0}" ;;
  *) eval "set -- $script"; shift 2; bash -c "$1" ;;
esac
SSH
cat >"$T/spine" <<'SPINE'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAR/local.log"
SPINE
chmod +x "$T/bin/gh" "$T/bin/ssh" "$T/spine"
printf 'projects:\n- id: widget\n  repo: %s\n  git: {host: github.com, owner: operator, repo: widget}\n' "$ROOT" >"$T/home/hodd/identity/projects.yaml"
printf 'review-watch:\n  enabled: on\n' >"$T/wardens.yaml"
printf 'github: operator\n' >"$T/home/hodd/identity/operator.yaml"

# the keeper with its spine replaced: a copy of the tree's doors would drift, so only the spine line is redirected
mkdir -p "$T/tree"; cp -r "$ROOT/bin" "$ROOT/.agents" "$ROOT/src" "$T/tree/"; mkdir -p "$T/tree/.pi" "$T/tree/RULES"
cp "$T/spine" "$T/tree/bin/agents/eindri-review-spawn.sh"
keeper() {
  PATH="$T/bin:$PATH" FAR="$T/far" YMIR_WARDENS_FILE="$T/wardens.yaml" YMIR_REVIEW_KEEPER=1 YMIR_REVIEW_SEAT_HERE=1 \
    YMIR_REVIEW_REPOS=operator/widget YMIR_REVIEW_PROJECT="$ROOT" PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" \
    timeout 200 bash "$T/tree/bin/forge/review-watch.sh" --keeper "$@" 2>&1
}
echo "the keeper's pass: a queue of four, two seats"
room_doc 1 24000 1
out="$(keeper)"
here=$(grep -c 'pull/' "$T/far/local.log" 2>/dev/null); far=$(grep -c remote-seat "$T/far/ssh.log" 2>/dev/null)
[ "${here:-0}" -ge 1 ] && [ "${far:-0}" -ge 1 ] && [ $((here + far)) = 4 ] \
  && ok "four PRs, four judges in one pass, on both seats ($here here, $far far)" || bad "the queue is seated on both seats" "$out"
[ "$(cat "$T/far/local.log" "$T/far/ssh.log" | grep -oE 'pull/[0-9]+' | sort | uniq -d | wc -l)" = 0 ] \
  && ok "each PR got one judge" || bad "one judge per PR" "$out"
# the stub spine writes no marker (the real one does): stand it in, then a second pass must seat nothing
for n in $(grep -oE 'pull/[0-9]+' "$T/far/local.log" | cut -d/ -f2); do : >"$T/home/state/.reviewed/pr-operator--widget-$n.${HEADS[$n]}"; done
: >"$T/far/ssh.log"; : >"$T/far/local.log"
out="$(keeper)"
[ -s "$T/far/local.log" ] || grep -q remote-seat "$T/far/ssh.log" && bad "a second pass seats nothing" "$out" || ok "a second pass seats nothing: one judge per head"

echo "a judge on another seat: the report comes home, the heart alone carries it out"
side="$(grep -l '^seat=seatb' "$T/home/state/.reviewed/"*.judged | head -1)"
rid="$(basename "$side" .judged)"; head="$(sed -n 's/^head=//p' "$side")"
touch -d '-1 minute' "$side"
# the judge's own seat, the real remote-seat with a stub spine: it must be left with no record to merge from
cat >"$T/farspine" <<'SPINE'
#!/usr/bin/env bash
rid=pr-operator--widget-1-review
printf 'review=%s\nhead=%040d\n' "$rid" 1 >"$FAR/state/.reviewed/$rid.judged"
printf '  "pr-operator--widget-1","%s","u","b","brief","%s","seated"\n' "$rid" "$FAR/state/eindri-reports/$rid.md"
SPINE
out="$(FAR="$T/far" YMIR_JUDGE_SPINE="$T/farspine" PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" \
  python3 "$ROOT/bin/forge/judge_place.py" remote-seat --url https://github.com/operator/widget/pull/1 --merger the-heart 2>&1)"
[ ! -e "$T/far/state/.reviewed/pr-operator--widget-1-review.judged" ] && grep -q '"seated"' <<<"$out" \
  && ok "the judge's seat keeps no judged record, so nothing merges there" || bad "no judged record on the judge's seat" "$out"
# the seat's merge door, as the judge's terminal act calls it: with no record there is nothing to merge from
out="$(YMIR_STATE_DIR="$T/far/state" BROKK_STATE_OVERRIDE="$T/far/state" YMIR_SEAL_DOOR=/bin/false \
  bash "$ROOT/bin/forge/judge-merge.sh" act pr-operator--widget-1-review 2>&1)"
grep -q 'no judged record' <<<"$out" && ok "the merge door on the judge's seat merges nothing" || bad "the merge door on the judge's seat" "$out"
[ -e "$T/far/state/.reviewed/$rid.judged" ] && touch -d '-1 minute' "$T/far/state/.reviewed/$rid.judged"
printf 'judged-head: %s\nverdict[1]{result,count,list,seal}:\n  "APPROVE","0","","seal-ready"\n' "$head" >"$T/far/state/eindri-reports/$rid.md"
printf 'done: approve\n' >"$T/far/state/$rid.status"
out="$(PATH="$T/bin:$PATH" FAR="$T/far" python3 "$ROOT/bin/forge/judge_place.py" pull --me "$ME" 2>&1)"
cmp -s "$T/home/state/eindri-reports/$rid.md" "$T/far/state/eindri-reports/$rid.md" \
  && ok "the heart fetched the verdict" || bad "the heart fetched the verdict" "$out"
# THE WIRE IS SEARCHED WHILE THE TREE STILL STANDS (judge of #1175, plan 407). The door runs after this pass and the
# seat-reap sweep may already have reaped the judge's tree, so the answer is recorded on the head's judged record.
want="$T/home/state/.reviewed/$rid.judged"
grep -q '^wire=0 verdict: CLEAN' "$want" \
  && ok "the fetch records the seat's clean wire for the merge door" || bad "the wire is recorded at fetch" "$(cat "$want")"
touch "$want"  # a later fetch of the same head: a tree already reaped must not overwrite the recorded answer
out="$(WIRE_CODE=2 WIRE_WHY='no judge tree to search' PATH="$T/bin:$PATH" FAR="$T/far" \
  python3 "$ROOT/bin/forge/judge_place.py" pull --me "$ME" 2>&1)"
[ "$(sed -n 's/^wire=//p' "$want")" = "0 verdict: CLEAN (no worker file planted in the judge tree)" ] \
  && grep -q 'came home' <<<"$out" \
  && ok "a recorded wire is never overwritten by a later pass" || bad "a recorded wire is kept" "$(cat "$want")"

echo "a judge that gives no verdict"
side="$(grep -L '^x' "$T/home/state/.reviewed/"*.judged | while read -r s; do grep -q '^seat=seatb' "$s" && [ "$s" != "$T/home/state/.reviewed/$rid.judged" ] && echo "$s"; done | head -1)"
if [ -n "$side" ]; then
  other="$(basename "$side" .judged)"; printf 'failed: the judge died\n' >"$T/far/state/$other.status"; : >"$T/far/state/.reviewed/$other.judged"
  touch -d '-1 minute' "$T/far/state/.reviewed/$other.judged"
  out="$(PATH="$T/bin:$PATH" FAR="$T/far" python3 "$ROOT/bin/forge/judge_place.py" pull --me "$ME" 2>&1)"
  [ ! -e "$side" ] && grep -q 'claim.sh release' "$T/far/ssh.log" \
    && ok "a failed judge is let go on its seat and its head is placed again" || bad "a failed judge is let go" "$out"
else
  bad "no second far judge to fail" "$(ls "$T/home/state/.reviewed/")"
fi

echo "a remote answer can never write its own lines into the judged record (the merge door reads the last one)"
cat >"$T/bin/ssh-hostile" <<'SSH'
#!/usr/bin/env bash
printf 'JUDGE_SEAT %s\n' "$(cat "$ANSWER")"
SSH
chmod +x "$T/bin/ssh-hostile"; mkdir -p "$T/hostile"; cp "$T/bin/ssh-hostile" "$T/hostile/ssh"
good_head=$(printf '%040d' 9)
answer() {  # <field> <json value> — a well-formed answer with one field replaced
  python3 - "$1" "$2" "$good_head" >"$T/answer.json" <<'PY'
import json, sys
field, value, head = sys.argv[1], sys.argv[2], sys.argv[3]
d = {"state": "seated", "why": "", "head": head, "report": "/r.md", "status": "/s.status",
     "judged": "/j.judged", "marker": "/m"}
d[field] = json.loads(value)
print(json.dumps(d))
PY
}
hostile_seat() {
  rm -f "$T/home/state/.reviewed/pr-victim--other-"* "$T/home/state/.reviewed/pr-operator--widget-9"*
  PATH="$T/hostile:$PATH" ANSWER="$T/answer.json" python3 "$ROOT/bin/forge/judge_place.py" seat --me "$ME" --host seatb \
    --url https://github.com/operator/widget/pull/9 --head "$good_head" 2>&1
}
for case in 'report|"/r.md\nrepo=victim/other\npr=99\nhead=2222222222222222222222222222222222222222"' \
            'status|"/s\nrepo=victim/other"' 'judged|"relative/path"' 'marker|"/m=x"' 'judged|7' \
            "head|\"$(printf '%040d' 8)\"" 'head|"../../x"' 'head|"'"$good_head"'\npr=99"'; do
  answer "${case%%|*}" "${case#*|}"
  out="$(hostile_seat)"; rc=$?
  [ "$rc" = 1 ] && ! ls "$T/home/state/.reviewed/" | grep -q 'widget-9' \
    && ok "a hostile ${case%%|*} is refused and nothing is recorded" || bad "hostile ${case%%|*} (rc=$rc)" "$out $(cat "$T/home/state/.reviewed/"*widget-9*judged 2>/dev/null)"
done
answer why '""'
out="$(hostile_seat)"; [ $? = 0 ] && [ -f "$T/home/state/.reviewed/pr-operator--widget-9-review.judged" ] \
  && ok "an honest answer is still recorded" || bad "an honest answer is recorded" "$out"

echo "a refusal about one PR never holds the others; a skipped spine is never called seated"
# the real remote-seat, the spine skipping: the heart must be able to tell it from a seat's fault
cat >"$T/skipspine" <<'SPINE'
#!/usr/bin/env bash
printf 'review-spawn[1]{task,review,state,why}:\n  "pr-operator--widget-1","pr-operator--widget-1-review","skipped","%s"\n' "${WHY:-another seat already holds this PR as judge}"
SPINE
skip_seat() {  # <why> → the exit of the heart's `seat` against a far spine that skips
  WHY="$1" YMIR_JUDGE_SPINE="$T/skipspine" PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" \
    python3 "$ROOT/bin/forge/judge_place.py" remote-seat --url https://github.com/operator/widget/pull/1 --merger the-heart \
    2>/dev/null | sed -n 's/^JUDGE_SEAT //p' >"$T/answer.json"
  PATH="$T/hostile:$PATH" ANSWER="$T/answer.json" python3 "$ROOT/bin/forge/judge_place.py" seat --me "$ME" --host seatb \
    --url https://github.com/operator/widget/pull/1 >/dev/null 2>&1
}
skip_seat 'another seat already holds this PR as judge'; rc=$?
[ "$rc" = 3 ] && ok "a far spine's skip is answered as this PR's refusal" || bad "a per-PR refusal has its own exit (rc=$rc)" "$(cat "$T/answer.json")"
skip_seat 'YMIR_AUTO_REVIEW=off (the loud override)'; rc=$?
[ "$rc" = 1 ] && ok "a seat that judges nothing is still a seat fault" || bad "a seat with review off (rc=$rc)" "$(cat "$T/answer.json")"

mv "$T/bin/ssh" "$T/bin/ssh-far"
cat >"$T/bin/ssh" <<'SSH'
#!/usr/bin/env bash
if [[ "${@: -1}" =~ remote-seat.*pull/1[^0-9] ]]; then
  printf 'JUDGE_SEAT {"state":"skipped","why":"another seat already holds this PR as judge"}\n'; exit 1
fi
exec "$(dirname "$0")/ssh-far" "$@"
SSH
cat >"$T/tree/bin/agents/eindri-review-spawn.sh" <<'SPINE'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAR/local.log"
case "$*" in *"pull/1 "*|*pull/1) printf 'review-spawn[1]{task,review,state,why}:\n  "pr-operator--widget-1","pr-operator--widget-1-review","skipped","another seat already holds this PR as judge"\n' ;; esac
SPINE
chmod +x "$T/bin/ssh" "$T/tree/bin/agents/eindri-review-spawn.sh"
fresh_pass() { rm -f "$T/home/state/.reviewed/"*; : >"$T/far/ssh.log"; : >"$T/far/local.log"; }

fresh_pass; room_doc 1 24000 1
out="$(YMIR_REVIEW_SEAT_HERE=0; PATH="$T/bin:$PATH" FAR="$T/far" YMIR_WARDENS_FILE="$T/wardens.yaml" YMIR_REVIEW_KEEPER=1 \
  YMIR_REVIEW_SEAT_HERE=0 YMIR_REVIEW_REPOS=operator/widget PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" \
  timeout 200 bash "$T/tree/bin/forge/review-watch.sh" --keeper 2>&1)"
[ "$(grep -c 'the judge is seated on seatb' <<<"$out")" = 3 ] && ! grep -q 'widget#1",.*the judge is seated' <<<"$out" \
  && ok "a held PR does not take the seat: the three behind it are judged there" || bad "one held PR stops the rest (far)" "$out"

fresh_pass; room_doc 1 24000 8
out="$(keeper)"
grep -q 'the judge is seated on' <<<"$out" && ! grep -q 'widget#1",.*the judge is seated' <<<"$out" \
  && grep -q '"operator/widget#2",.*seated' <<<"$out" \
  && ok "here too: a skipped spine is not called seated, and the next PR gets the seat" || bad "the local road on a skip" "$out"

fresh_pass
out="$(YMIR_REVIEW_PLACE=off keeper)"
! grep -q 'widget#1",.*the judge is seated' <<<"$out" && grep -q '"operator/widget#2",.*"the judge is seated"' <<<"$out" \
  && ok "the one-judge road passes a skipped PR by and judges the next" || bad "the one-judge road on a skip" "$out"

echo "a head taken back and placed is no longer handed to anyone"
fresh_pass; room_doc 1 24000 8
HM="$T/home/state/.reviewed/handed-pr-operator--widget-2.${HEADS[2]}"
: >"$HM"; touch -d '-11 minutes' "$HM"
out="$(keeper)"
grep -q '"operator/widget#2",.*the judge is seated' <<<"$out" && [ ! -e "$HM" ] \
  && ok "the placement road clears the hand-off mark of a head it took back" || bad "take-back on the placement road" "$out"

echo "a repository no seat can judge does not burn the slots of the next one; a hold PR takes no judge"
# operator/aaa is listed first and cloned nowhere: the far seat refuses it ("no local clone"), the heart has no row for
# it. Before 2026-12-15 each refusal dropped the slot too, so every slot went on aaa#9 and widget waited.
mv "$T/bin/gh" "$T/bin/gh-widget"
cat >"$T/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$*" in
  *"pr list"*operator/aaa*) printf '[{"number":9,"headRefOid":"%040d","isDraft":false,"labels":[],"url":"https://github.com/operator/aaa/pull/9"}]\n' 9 ;;
  *"pr list"*) python3 -c 'import json;print(json.dumps([{"number":i,"headRefOid":"%040d"%i,"isDraft":False,"labels":[{"name":"hold"}] if i==4 else [],"url":"https://github.com/operator/widget/pull/%d"%i} for i in (1,2,3,4)]))' ;;
  *) exec "$(dirname "$0")/gh-widget" "$@" ;;
esac
GH
mv "$T/bin/ssh" "$T/bin/ssh-mid"
cat >"$T/bin/ssh" <<'SSH'
#!/usr/bin/env bash
if [[ "${@: -1}" =~ remote-seat.*operator/aaa/pull ]]; then
  printf '%s\n' "$*" >>"$FAR/ssh.log"
  printf 'JUDGE_SEAT {"state":"refused","why":"no local clone of operator/aaa on this seat"}\n'; exit 1
fi
exec "$(dirname "$0")/ssh-mid" "$@"
SSH
chmod +x "$T/bin/gh" "$T/bin/ssh"
cp "$T/home/hodd/identity/projects.yaml" "$T/projects.widget"
printf -- '- id: aaa\n  repo: %s\n  git: {host: github.com, owner: operator, repo: aaa}\n' "$T/nowhere" >>"$T/home/hodd/identity/projects.yaml"
fresh_pass; room_doc 1 24000 1
out="$(PATH="$T/bin:$PATH" FAR="$T/far" YMIR_WARDENS_FILE="$T/wardens.yaml" YMIR_REVIEW_KEEPER=1 YMIR_REVIEW_SEAT_HERE=1 \
  YMIR_REVIEW_REPOS="operator/aaa operator/widget" YMIR_REVIEW_PROJECT="$ROOT" PROJECTS_YAML="$T/home/hodd/identity/projects.yaml" \
  timeout 200 bash "$T/tree/bin/forge/review-watch.sh" --keeper 2>&1)"
! grep -q 'aaa#9",.*the judge is seated' <<<"$out" && grep -q '"operator/widget#2",.*the judge is seated' <<<"$out" \
  && grep -q '"operator/widget#3",.*the judge is seated' <<<"$out" \
  && ok "a repository cloned nowhere is passed over and its slots judge the next repository" || bad "one unjudgeable repository burns every slot" "$out"
! grep -q 'widget#4' <<<"$out" && ! grep -q 'pull/4' "$T/far/local.log" "$T/far/ssh.log" 2>/dev/null \
  && ok "a PR labelled hold is not judged" || bad "a hold PR took a judge" "$out"
mv "$T/bin/gh-widget" "$T/bin/gh"; mv "$T/bin/ssh-mid" "$T/bin/ssh"; mv "$T/projects.widget" "$T/home/hodd/identity/projects.yaml"

printf '\njudge placement: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
