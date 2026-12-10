#!/usr/bin/env bash
# test_job.sh — a job shared between machines (plan 386): pieces in the claims ledger, checked hand-over,
# split, stalls told once, and the per-machine record. A scratch home and two scratch repos; no real fleet.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
JOB="$ROOT/bin/fleet/job.sh"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
has()  { if grep -qF -- "$2" <<<"$3"; then good "$1"; else bad "$1" "$3"; fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/home/state" CLAIM_NO_SYNC=1 PYTHONDONTWRITEBYTECODE=1
unset YMIR_HOARD YMIR_ERRAND CLAIM_NOW
mkdir -p "$YMIR_HOME/hodd" "$YMIR_STATE_DIR" "$T/out"; git -C "$YMIR_HOME" init -q
a() { YMIR_SEAT=alpha bash "$JOB" "$@" 2>&1; }
b() { YMIR_SEAT=beta  bash "$JOB" "$@" 2>&1; }

o="$(a new film --owner owner-seat --piece "stills=file:$T/out/still.png" --piece "clip=file:$T/out/clip.mp4" --after clip=stills --pace 600)"
has "a job opens its pieces" "2 piece(s) opened" "$o"
[ -f "$(ls -d "$YMIR_HOME"/state/claims/job_film.stills-*)/coder" ] && good "a piece is a claim in the claims ledger" || bad "claim file"
o="$(a new film --owner x --piece "stills=file:x")"; has "a job is opened once" "already exists" "$o"
o="$(a new bad --owner x --piece "p=wish:x")"; has "an artifact it cannot check is refused" "not a piece" "$o"

a split film --seat alpha=1 >/dev/null; o="$(a show film)"; has "split assigns the open pieces" '"clip","open","","alpha"' "$o"
o="$(a split film --seat alpha=1 --seat beta=1)"; has "split re-balances by weight" '"beta","1"' "$o"
a new many --owner o --piece p1=file:x --piece p2=file:x --piece p3=file:x >/dev/null
o="$(a split many --seat alpha=2 --seat beta=1)"; has "a 2:1 split of three" '"alpha","2"' "$o"

# produce on one seat, consume on the other (clip sorts first, so the two weights put clip on alpha, stills on beta)
a split film --seat alpha=1 --seat beta=1 >/dev/null
o="$(a next film)"; has "the consumer waits for its input" "waits for stills" "$o"
o="$(a claim film clip)"; has "a piece that cannot start is refused" "waits for stills" "$o"
o="$(a claim film stills)"; has "another seat's piece is refused" "assigned to beta" "$o"
o="$(b claim film)"; has "the producer takes its ready piece" '"job:film.stills","coder","beta"' "$o"
printf 'png' >"$T/out/still.png"
o="$(b done film stills)"; has "the maker cannot say a handed-over file is done" "the receiver runs" "$o"
o="$(a done film stills --at "$T/out/missing.png")"; has "a false done is refused by the receiver" "no file at" "$o"
o="$(a stalls)"; has "the refusal is a stall with its reason" "no file at" "$o"
o="$(a done film stills --at "$T/out/still.png")"; has "the receiver's check makes it done" "done: film.stills" "$o"
o="$(YMIR_SEAT=beta bash "$ROOT/bin/agents/claim.sh" take job:film.stills 2>&1)"; has "a done piece is not taken again" "is not taken again" "$o"
o="$(a next film)"; has "the consumer sees its input ready" '"clip","yes"' "$o"
mv "$T/out/still.png" "$T/out/still.gone"
o="$(a next film)"; has "done elsewhere but not here is said" "is marked done but is not here" "$o"
mv "$T/out/still.gone" "$T/out/still.png"

# stalls reach the producer, the consumer and the owner, once
a claim film clip >/dev/null
cat >"$T/tell.sh" <<S
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$T/told"; exit \${TELL_RC:-0}
S
later=$(( $(date +%s) + 1500 ))
o="$(TELL_RC=1 CLAIM_NOW=$later YMIR_JOB_TELL="$T/tell.sh" a stalls --tell)"; has "a tell that fails is said so" '"FAILED"' "$o"
: >"$T/told"
o="$(CLAIM_NOW=$later YMIR_JOB_TELL="$T/tell.sh" a stalls --tell)"; has "a piece past twice its pace is a stall" "the pace is 10 min" "$o"
has "the holder and the owner are told" "--to alpha --to owner-seat" "$(cat "$T/told")"
: >"$T/told"; CLAIM_NOW=$((later + 300)) YMIR_JOB_TELL="$T/tell.sh" a stalls --tell >/dev/null
grep -q "film is stuck at clip" "$T/told" && bad "told once" "$(cat "$T/told")" || good "the same stall is told once"

# a commit that does not exist, one that was never pushed, an old one, and a real one
g() { git -C "$1" -c user.name=t -c user.email=t@example.org "${@:2}"; }
git init -q --bare "$T/origin.git"; git clone -q "$T/origin.git" "$T/maker" 2>/dev/null
GIT_COMMITTER_DATE="2001-01-01T00:00:00Z" g "$T/maker" commit -q --allow-empty -m old; g "$T/maker" push -q origin HEAD:main
old="$(g "$T/maker" rev-parse HEAD)"; git clone -q -b main "$T/origin.git" "$T/taker"
a new code --owner o --piece "change=commit:$T/taker@origin/main" >/dev/null
o="$(a done code change --at deadbeef1234)"; has "a commit that does not exist is caught" "does not exist" "$o"
o="$(a done code change --at "$old")"; has "an older commit reported as this work is caught" "older than the job" "$o"
g "$T/maker" commit -q --allow-empty -m new; new="$(g "$T/maker" rev-parse HEAD)"
o="$(a done code change --at "$new")"; has "an unpushed commit is not done" "does not exist" "$o"
g "$T/maker" push -q origin HEAD:main
a report code change --at "$new" >/dev/null
o="$(a done code change)"; has "the pushed commit is done, from the producer's report" "done: code.change" "$o"

# the machine record
cat >"$T/smi" <<'S'
#!/usr/bin/env bash
echo "Some GPU, 16384"
S
printf '#!/usr/bin/env bash\nprintf "models[1]{provider,model}:\\n  \\"prov\\",\\"m1\\",\\"1\\"\\n"\n' >"$T/catalog"
chmod +x "$T/smi"; MR="$ROOT/bin/fleet/machine-record.sh"
export YMIR_RAIL_PORTS=1 LLAMA_SWAP_API_KEY=   # no rail and no vault read: this machine's own must not answer
printf '{"heart":"alpha","hosts":{"alpha":{"roles":["heart"]}}}' >"$T/fleet.json"
YMIR_SEAT=alpha YMIR_FLEET_REGISTRY="$T/fleet.json" YMIR_MACHINE_NVIDIA_SMI="$T/smi" YMIR_MACHINE_CATALOG="$T/catalog" bash "$MR" write >/dev/null
YMIR_SEAT=beta YMIR_FLEET_REGISTRY="$T/none.json" YMIR_MACHINE_NVIDIA_SMI=/bin/false YMIR_MACHINE_CATALOG="$T/none" bash "$MR" write >/dev/null
o="$(bash "$MR" fit vram=8000 model=prov/m1 always-on)"; has "a job's needs find the machine that fits" 'machines[1]' "$o"
o="$(bash "$MR" show)"; has "what could not be read is named, not guessed" '"roles gpus models rail"' "$o"
bash "$MR" fit vram=999999 >/dev/null && bad "nothing fits" || good "no machine fits: said by exit code"

printf '\nshared jobs: %s ok, %s failed\n' "$ok" "$fail"; [ "$fail" = 0 ]
