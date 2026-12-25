#!/usr/bin/env bash
# utgard-apk.sh — build one Android APK in one labelled, ephemeral container on a build host of the
# fleet, harvest it to this machine, delete everything by name and label, and prove it is gone
# (plan 462 P3).
#
#   utgard-apk.sh <host> [--ssh <alias>] --repo <owner/name> --ref <tag> --app <label> [options]
#   utgard-apk.sh <host> [--ssh <alias>] --cleanup-check <run-id>
#   utgard-apk.sh --version | --help
#
# Options for a build:
#   --out DIR        where the APK lands here (default ~/apk/<app>-<ref>)
#   --subdir DIR     the Gradle project inside the repo (default android)
#   --task TASK      the Gradle task (default :app:assembleRelease)
#   --apk PATH       the APK, relative to --subdir (default app/build/outputs/apk/release/app-release.apk)
#   --image IMG      the JDK 17 image (default eclipse-temurin:17-jdk)
#   --memory M       the container's memory cap (default 6g); --cpus N (default 4)
#   --keep           keep the container on failure for inspection (default: delete, the log is harvested)
#   --prop KEY=VALUE a Gradle -P property, repeatable; sent over stdin into the box, never to the host's
#                    disk. A shared build host takes NO private value (an operator's address, a key):
#                    give it a neutral placeholder and build the private release where the value lives.
#
# The laws (plan 462, a shared build host's cleanup law):
#   · the host's fleet row must say builds: true — a hand or the heart never builds;
#   · ONE build at a time on the host: a running container labelled utgard.kind=apk refuses a second;
#   · everything carries --label utgard.run=<id>, the container is NAMED utgard-<id>, and it is
#     deleted by that name — never `docker system prune`, never a volume prune, never `$(docker ps -aq)`,
#     because other stacks live on a build host;
#   · no secret and no signing key goes to the host: the repo is cloned anonymously and the build
#     signs with the Android debug key when no signing file is present;
#   · harvest before delete: the APK, its sha256 and the build log are copied here and the checksum
#     is verified on both ends before the container is removed;
#   · the cleanup proof prints NOTHING: no container, no volume, no temp dir for the run id.
#
# Exit: 0 built, harvested, verified and clean · 1 build or harvest failed · 2 usage ·
#       3 refused (not a build host, or another APK build is running) · 4 cleanup proof not empty or could not run.
# card:
#   id: utgard-apk
#   name: Utgård's APK forge
#   does: build an Android APK in one labelled ephemeral container on a fleet build host, harvest and verify it, delete by name and label, prove the cleanup empty
#   when: an Android release must be built and the heart must not run Gradle
#   run: bin/forge/utgard-apk.sh <host> --ssh <alias> --repo <owner/name> --ref <tag> --app <label>
#   effect: write, network
#   test: bin/forge/tests/test_utgard_apk.sh
#   reason: utgard-remote runs a command and keeps a failed box; an APK needs one-at-a-time, the harvest (copy out and a checksum verified on both ends), a delete of the image it pulled, and an empty proof scoped to the run's label — a different contract
# end card
set -u
VERSION="1.0.0"
usage() { sed -n '2,35p' "$0" | sed 's/^# \{0,1\}//'; }
say() { printf '%s\n' "$*"; }
die() { say "utgard-apk: $*" >&2; exit "${2:-1}"; }

[ "${1:-}" = "--version" ] && { say "utgard-apk $VERSION"; exit 0; }
case "${1:-}" in -h|--help) usage; exit 0 ;; esac
[ "$#" -ge 1 ] || { usage; exit 2; }
HOST="$1"; shift
SSH_HOST="$HOST"
if [ "${1:-}" = "--ssh" ]; then SSH_HOST="${2:?--ssh needs an ssh alias}"; shift 2; fi

_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$_HERE/../vault/hoard-lib.sh"
ymir_home_root YMIR_HOME_DIR
# TWO ssh connections: one shared master (ControlMaster) for status, copy and cleanup calls,
# retried on a drop, plus one dedicated build stream below so a stdin-fed session cannot hang
# the master. A build opening a dozen sessions timed out the second build of the night under a
# hardened host's fail2ban (2026-12-25). The socket lives in a SHORT folder: a Unix socket path
# over 108 bytes makes ssh fail with 255.
CM_DIR="$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/uapk.XXXXXX")"
SSH_BASE=(-o BatchMode=yes -o ConnectTimeout=15)
SSH_OPTS=("${SSH_BASE[@]}" -o ControlMaster=auto -o "ControlPath=$CM_DIR/cm" -o ControlPersist=120)
trap 'ssh -o "ControlPath=$CM_DIR/cm" -O exit "$SSH_HOST" >/dev/null 2>&1; rm -rf "$CM_DIR"' EXIT
remote() {  # retried up to three times: a dropped connection is not a failed build (the build's own stdin call is not retried)
    local rc try
    for try in 1 2 3; do
        ssh "${SSH_OPTS[@]}" "$SSH_HOST" "$@" </dev/null; rc=$?
        [ "$rc" = 255 ] || return "$rc"
        [ "$try" = 3 ] || sleep "${UTGARD_APK_RETRY_SLEEP:-20}"
    done
    return "$rc"
}

builds="$(python3 - "$YMIR_HOME_DIR/hodd/data/fleet.json" "$HOST" <<'PY' 2>/dev/null
import json, sys
try:
    v = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
    print("true" if v.get("builds") is True else ("false" if v else "unknown"))
except Exception:
    print("unknown")
PY
)"
case "$builds" in
    true) ;;
    false) die "refused: $HOST is in the fleet registry with builds: false — a hand or a heart never builds" 3 ;;
    *) die "refused: $HOST is not a build host in the fleet registry" 3 ;;
esac

safe_id() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '-' | tr 'A-Z' 'a-z'; }

# The proof: every line empty, or the run is not clean. A failed remote call is never clean:
# the proof's own rc (ssh 255 unreachable, or a docker query failed) is returned to the caller.
cleanup_proof() {  # <id> → prints what is left of the run on the host; nothing means clean; rc != 0 means the proof failed
    local id="$1" out rc
    out="$(remote "rc=0
docker ps -a --filter label=utgard.run=$id --format '{{.Names}}' || rc=\$?
docker volume ls --filter label=utgard.run=$id --format '{{.Name}}' || rc=\$?
docker network ls --filter label=utgard.run=$id --format '{{.Name}}' || rc=\$?
[ -d /tmp/utgard-$id ] && printf '%s\n' /tmp/utgard-$id
exit \$rc")"
    rc=$?
    [ -n "$out" ] && printf '%s\n' "$out"
    return "$rc"
}

cleanup_left() {  # <why> → sets LEFT; a failed proof refuses instead of claiming clean
    local why="$1" rc
    LEFT="$(cleanup_proof "$ID")"; rc=$?
    if [ "$rc" -ne 0 ]; then
        say "utgard-apk: cleanup proof FAILED for $ID ($why): remote returned $rc — cannot prove the host is clean" >&2
        exit 4
    fi
}

if [ "${1:-}" = "--cleanup-check" ]; then
    ID="$(safe_id "${2:?--cleanup-check needs <run-id>}")"
    cleanup_left "cleanup-check"
    [ -z "$LEFT" ] && exit 0
    say "$LEFT"; exit 4
fi

REPO=""; REF=""; APP=""; OUT=""; SUBDIR="android"; TASK=":app:assembleRelease"
APK="app/build/outputs/apk/release/app-release.apk"; IMG="eclipse-temurin:17-jdk"
MEM="6g"; CPUS="4"; KEEP=0; PROPS=()
while [ "$#" -gt 0 ]; do
    case "$1" in
        --repo) REPO="${2:?}"; shift 2 ;;
        --ref) REF="${2:?}"; shift 2 ;;
        --app) APP="${2:?}"; shift 2 ;;
        --out) OUT="${2:?}"; shift 2 ;;
        --subdir) SUBDIR="${2:?}"; shift 2 ;;
        --task) TASK="${2:?}"; shift 2 ;;
        --apk) APK="${2:?}"; shift 2 ;;
        --image) IMG="${2:?}"; shift 2 ;;
        --memory) MEM="${2:?}"; shift 2 ;;
        --cpus) CPUS="${2:?}"; shift 2 ;;
        --keep) KEEP=1; shift ;;
        --prop)
            kv="${2:?--prop needs KEY=VALUE}"; k="${kv%%=*}"
            case "$kv" in *=*) ;; *) die "--prop needs KEY=VALUE" 2 ;; esac
            printf '%s' "$k" | grep -Eq '^[A-Za-z][A-Za-z0-9_.]*$' || die "--prop key $k is not a Gradle property name" 2
            PROPS+=("-P$kv"); shift 2 ;;
        *) die "unknown option $1" 2 ;;
    esac
done
[ -n "$REPO" ] && [ -n "$REF" ] && [ -n "$APP" ] || die "a build needs --repo, --ref and --app" 2
case "$REPO" in */*) ;; *) die "--repo must be owner/name" 2 ;; esac
case "$REPO$REF$SUBDIR$TASK$APK$IMG$MEM$CPUS" in *[\'\"\;\&\|\`\$\ ]*) die "refused: an argument carries shell characters" 2 ;; esac

ID="$(safe_id "apk-$APP-$REF-$(date -u +%Y%m%d%H%M%S)")"
NAME="utgard-$ID"
TMPR="/tmp/utgard-$ID"
OUT="${OUT:-$HOME/apk/$(safe_id "$APP-$REF")}"
mkdir -p "$OUT" || die "cannot make $OUT"

say "utgard-apk: run $ID on $HOST — $REPO@$REF ($TASK), memory $MEM, cpus $CPUS"

# one APK build at a time on the host
busy="$(remote "docker ps --filter label=utgard.kind=apk --format '{{.Names}}'")" || die "cannot reach $SSH_HOST"
[ -z "$busy" ] || die "refused: another APK build is running on $HOST ($busy) — one at a time" 3

# was the image here before us? then it is not ours to remove
had_image=0
remote "docker image inspect $IMG >/dev/null 2>&1" && had_image=1
[ "$had_image" = 1 ] || remote "docker pull -q $IMG >/dev/null" || die "could not pull $IMG on $HOST"

cleanup() {
    remote "docker rm -f $NAME >/dev/null 2>&1; rm -rf $TMPR" || return 1
    [ "$had_image" = 1 ] || remote "docker rmi $IMG >/dev/null 2>&1" || return 1
}

remote "mkdir -p $TMPR && docker run -d --name $NAME --label utgard.run=$ID --label utgard.kind=apk --label utgard.ttl=3h --label utgard.host=$HOST --memory $MEM --cpus $CPUS $IMG sleep infinity >/dev/null" \
    || { cleanup; die "could not start $NAME on $HOST"; }

# The build runs inside the box from a script on stdin; it needs no file on the host. --prop values
# travel the same way (stdin, never the host's disk or a process argument there) and die with the box.
# This one call has its OWN connection: over the shared one the stdin-fed session never closed after
# the box's bash exited, and the door hung with a finished APK inside (2026-12-25).
{
printf 'PROPS=('; for p in "${PROPS[@]+"${PROPS[@]}"}"; do printf '%q ' "$p"; done; printf ')\n'
cat <<'BOX'
set -uo pipefail
mkdir -p /out /work
build() {
echo "== box: $(uname -m), $(nproc) cpus, $(awk '/MemTotal/{print int($2/1024)" MiB"}' /proc/meminfo)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq && apt-get install -y -qq git unzip curl ca-certificates >/dev/null || { echo "apt failed"; return 1; }
export ANDROID_HOME=/work/android-sdk ANDROID_SDK_ROOT=/work/android-sdk
mkdir -p "$ANDROID_HOME/cmdline-tools"
curl -fsSL -o /work/clt.zip "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" || { echo "sdk download failed"; return 1; }
unzip -q /work/clt.zip -d /work/clt && mv /work/clt/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
SDKM="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
yes | "$SDKM" --licenses >/dev/null 2>&1
"$SDKM" "platform-tools" "platforms;android-35" "build-tools;35.0.0" >/dev/null || { echo "sdkmanager failed"; return 1; }
git -c advice.detachedHead=false clone -q --depth 1 --branch "$REF" "https://github.com/$REPO.git" /work/src || { echo "clone failed"; return 1; }
echo "== source: $REPO@$REF $(git -C /work/src rev-parse HEAD)"
cd "/work/src/$SUBDIR" || return 1
export GRADLE_USER_HOME=/work/gradle GRADLE_OPTS="-Xmx512m -Dorg.gradle.daemon=false"
./gradlew --no-daemon --max-workers=1 -Dorg.gradle.jvmargs=-Xmx3g -Pkotlin.compiler.execution.strategy=in-process "${PROPS[@]+"${PROPS[@]}"}" "$TASK" < /dev/null || { echo "gradle failed"; return 1; }
[ -f "$APK" ] || { echo "no APK at $APK"; return 1; }
cp "$APK" /out/app.apk
( cd /out && sha256sum app.apk > app.apk.sha256 )
echo "== built: $(cat /out/app.apk.sha256)"
}
# a plain pipe, not `exec > >(tee …)`: a process substitution outlives the script and held the ssh
# session open for a quarter of an hour after a failed build (2026-12-25)
build 2>&1 | tee /out/build.log
exit "${PIPESTATUS[0]}"
BOX
} | ssh "${SSH_BASE[@]}" "$SSH_HOST" "docker exec -i -e REPO=$REPO -e REF=$REF -e SUBDIR=$SUBDIR -e TASK=$TASK -e APK=$APK $NAME bash -s"
rc=${PIPESTATUS[1]}

# harvest: the log always, the APK when it was built
remote "docker cp $NAME:/out/. $TMPR/ >/dev/null 2>&1; ls $TMPR" >/dev/null
scp -q "${SSH_OPTS[@]}" "$SSH_HOST:$TMPR/build.log" "$OUT/build.log" 2>/dev/null
if [ "$rc" -ne 0 ]; then
    say "utgard-apk: the build FAILED (exit $rc) — log at $OUT/build.log"
    if [ "$KEEP" = 1 ]; then
        say "  kept: $NAME on $HOST; remove with: ssh $SSH_HOST 'docker rm -f $NAME; rm -rf $TMPR'"
        exit 1
    fi
    cleanup || true
    cleanup_left "after failed build"
    [ -z "$LEFT" ] || { say "cleanup NOT empty:"; say "$LEFT"; exit 4; }
    exit 1
fi

base="$(safe_id "$APP")-android-${REF#android-}.apk"
far_sum="$(remote "cd $TMPR && sha256sum -c app.apk.sha256 >/dev/null && cut -d' ' -f1 app.apk.sha256")" \
    || { cleanup; die "the checksum did not verify on $HOST"; }
scp -q "${SSH_OPTS[@]}" "$SSH_HOST:$TMPR/app.apk" "$OUT/$base" || { cleanup; die "could not copy the APK here"; }
near_sum="$(sha256sum "$OUT/$base" | cut -d' ' -f1)"
[ -n "$far_sum" ] && [ "$far_sum" = "$near_sum" ] || { cleanup; die "checksum mismatch: $HOST $far_sum, here $near_sum"; }
printf '%s  %s\n' "$near_sum" "$base" > "$OUT/$base.sha256"
say "utgard-apk: harvested $OUT/$base (sha256 $near_sum, verified on both ends)"

cleanup || true
cleanup_left "after build"
if [ -n "$LEFT" ]; then say "utgard-apk: cleanup proof NOT empty for $ID:"; say "$LEFT"; exit 4; fi
say "utgard-apk: cleanup proof for $ID is empty (container, volumes, networks, $TMPR)"
exit 0
