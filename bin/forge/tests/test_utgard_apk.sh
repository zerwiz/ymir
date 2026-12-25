#!/usr/bin/env bash
# test_utgard_apk.sh — Utgård's APK forge (plan 462): a fake ssh, a fake scp, a fake fleet registry.
# No real host, container or build is touched.
set -u
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/forge/utgard-apk.sh"
ok=0; fail=0
good() { ok=$((ok+1)); printf 'ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '     %s\n' "$2"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/fakehome/hodd/data" "$T/bin" "$T/out"
cat >"$T/fakehome/hodd/data/fleet.json" <<'J'
{"hosts":{"builder":{"builds":true},"heart":{"builds":false}}}
J
export YMIR_HOME="$T/fakehome" LOG="$T/ssh.log" STDIN_LOG="$T/stdin.log" UTGARD_APK_RETRY_SLEEP=0
export FAKE_SUM; FAKE_SUM="$(printf 'APK\n' | sha256sum | cut -d' ' -f1)"
# the fake host: BUSY=1 → another APK build runs; BUILD_RC → the build's exit; LEFT=1 → the proof finds a leftover;
# UNREACHABLE=1 → every ssh call fails 255; PROOF_FAIL=1 → only the cleanup proof's ssh fails 255
cat >"$T/bin/ssh" <<'S'
#!/usr/bin/env bash
RN="${!#}"
case " $* " in *" -O exit "*) exit 0 ;; esac
[ "${UNREACHABLE:-0}" = 1 ] && exit 255
printf '%s\n' "$RN" >>"$LOG"
case "$RN" in
  *"docker ps --filter label=utgard.kind=apk"*) [ "${BUSY:-0}" = 1 ] && echo utgard-apk-other; exit 0 ;;
  *"docker image inspect"*) exit "${NO_IMAGE:-0}" ;;
  *"docker exec -i"*) cat >"$STDIN_LOG"; exit "${BUILD_RC:-0}" ;;
  *"sha256sum -c"*) echo "$FAKE_SUM" ;;
  *"docker ps -a --filter label=utgard.run="*)
    [ "${PROOF_FAIL:-0}" = 1 ] && exit 255
    [ "${LEFT:-0}" = 1 ] && echo utgard-leftover
    exit 0 ;;
esac
exit 0
S
cat >"$T/bin/scp" <<'S'
#!/usr/bin/env bash
src="${@: -2:1}"; dst="${!#}"
case "$src" in *build.log) echo "the log" >"$dst" ;; *app.apk) printf 'APK\n' >"$dst" ;; esac
S
chmod +x "$T/bin/ssh" "$T/bin/scp"
export PATH="$T/bin:$PATH"
run() { : >"$LOG"; bash "$DOOR" "$@" >"$T/stdout" 2>&1; echo $?; }

out="$(bash "$DOOR" --version)"; [ "${out%% *}" = utgard-apk ] && good "--version answers" || bad "--version answers" "$out"

rc="$(run heart --repo o/r --ref android-1.0.0 --app a --out "$T/out/x")"
[ "$rc" = 3 ] && good "refuses the heart (builds: false)" || bad "refuses the heart" "rc=$rc"
rc="$(run nowhere --repo o/r --ref android-1.0.0 --app a --out "$T/out/x")"
[ "$rc" = 3 ] && good "refuses a host not in the registry" || bad "refuses a host not in the registry" "rc=$rc"
rc="$(run builder --repo o/r --ref 'x;rm' --app a --out "$T/out/x")"
[ "$rc" = 2 ] && good "refuses shell characters in an argument" || bad "refuses shell characters" "rc=$rc"
rc="$(run builder --repo o/r --ref android-1.0.0 --app a --prop 'bad key=1' --out "$T/out/x")"
[ "$rc" = 2 ] && good "refuses a --prop that is not a property name" || bad "refuses a bad --prop" "rc=$rc"

rc="$(BUSY=1 run builder --repo o/r --ref android-1.0.0 --app a --out "$T/out/x")"
[ "$rc" = 3 ] && good "one at a time: a running APK build refuses a second" || bad "one at a time" "rc=$rc"
grep -q 'docker run' "$LOG" && bad "a refused second build starts no container" || good "a refused second build starts no container"

# the good road
rc="$(run builder --repo o/r --ref android-1.0.0 --app demo --prop demoUrl=https://demo.invalid/ --out "$T/out/ok")"
[ "$rc" = 0 ] && good "a build that passes exits 0" || bad "a build that passes exits 0" "rc=$rc $(cat "$T/stdout")"
grep -q -- '--label utgard.run=apk-demo-android-1.0.0-' "$LOG" && good "the container carries utgard.run" || bad "the container carries utgard.run"
grep -q -- '--label utgard.kind=apk' "$LOG" && good "the container carries utgard.kind=apk" || bad "the container carries utgard.kind=apk"
grep -q -- '--name utgard-apk-demo-' "$LOG" && good "the container is named" || bad "the container is named"
grep -q -- '--memory 6g --cpus 4' "$LOG" && good "the container is capped" || bad "the container is capped"
grep -q 'docker rm -f utgard-apk-demo-' "$LOG" && good "deleted by its name" || bad "deleted by its name"
grep -qE 'prune|docker ps -aq|\$\(docker' "$LOG" && bad "never a prune or a blind sweep" "$(grep -E 'prune|ps -aq' "$LOG")" || good "never a prune or a blind sweep"
grep -q 'docker rmi' "$LOG" && bad "an image that was already there is not removed" || good "an image that was already there is not removed"
grep -q -- '-PdemoUrl=https://demo.invalid/' "$STDIN_LOG" && good "--prop travels on stdin into the box" || bad "--prop travels on stdin"
grep -q 'demo.invalid' "$LOG" && bad "--prop never appears in a host command line" || good "--prop never appears in a host command line"
[ -f "$T/out/ok/demo-android-1.0.0.apk" ] && good "the APK is harvested here" || bad "the APK is harvested here" "$(ls "$T/out/ok")"
grep -q "$FAKE_SUM" "$T/out/ok/demo-android-1.0.0.apk.sha256" 2>/dev/null && good "its checksum file is written" || bad "its checksum file is written"
grep -q 'cleanup proof for .* is empty' "$T/stdout" && good "the cleanup proof is empty and said" || bad "the cleanup proof is said" "$(cat "$T/stdout")"

rc="$(NO_IMAGE=1 run builder --repo o/r --ref android-1.0.0 --app demo --out "$T/out/ok2")"
[ "$rc" = 0 ] && grep -q 'docker rmi eclipse-temurin:17-jdk' "$LOG" && good "an image it pulled is removed after" || bad "an image it pulled is removed" "rc=$rc"

# a failed build: the log is harvested, everything is deleted
rc="$(BUILD_RC=1 run builder --repo o/r --ref android-1.0.0 --app demo --out "$T/out/bad")"
[ "$rc" = 1 ] && good "a failed build exits 1" || bad "a failed build exits 1" "rc=$rc"
[ -f "$T/out/bad/build.log" ] && good "a failed build's log is harvested" || bad "a failed build's log is harvested"
grep -q 'docker rm -f utgard-apk-demo-' "$LOG" && good "a failed build's box is deleted" || bad "a failed build's box is deleted"
rc="$(BUILD_RC=1 run builder --repo o/r --ref android-1.0.0 --app demo --keep --out "$T/out/bad2")"
[ "$rc" = 1 ] && ! grep -q 'docker rm -f' "$LOG" && good "--keep keeps a failed box" || bad "--keep keeps a failed box" "rc=$rc"

# a proof that is not empty is a failure
rc="$(LEFT=1 run builder --repo o/r --ref android-1.0.0 --app demo --out "$T/out/left")"
[ "$rc" = 4 ] && good "a leftover in the proof exits 4" || bad "a leftover in the proof exits 4" "rc=$rc"
rc="$(run builder --cleanup-check apk-demo-x)"
[ "$rc" = 0 ] && [ ! -s "$T/stdout" ] && good "--cleanup-check prints nothing when clean" || bad "--cleanup-check prints nothing" "rc=$rc $(cat "$T/stdout")"

# a proof that could not run is never clean: unreachable host and dropped proof both exit 4
rc="$(UNREACHABLE=1 run builder --cleanup-check apk-demo-x)"
[ "$rc" = 4 ] && good "--cleanup-check on an unreachable host exits 4" || bad "--cleanup-check on an unreachable host exits 4" "rc=$rc $(cat "$T/stdout")"
grep -q 'cleanup proof FAILED' "$T/stdout" && good "--cleanup-check names the failed remote" || bad "--cleanup-check names the failed remote" "$(cat "$T/stdout")"
grep -q 'proof for .* is empty' "$T/stdout" && bad "--cleanup-check does not claim clean when unreachable" "$(cat "$T/stdout")" || good "--cleanup-check does not claim clean when unreachable"
rc="$(PROOF_FAIL=1 run builder --repo o/r --ref android-1.0.0 --app demo --out "$T/out/prooffail")"
[ "$rc" = 4 ] && good "a cleanup proof that loses its remote exits 4" || bad "a cleanup proof that loses its remote exits 4" "rc=$rc $(cat "$T/stdout")"

printf '\n%d ok, %d failed\n' "$ok" "$fail"
[ "$fail" = 0 ]
