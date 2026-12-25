#!/usr/bin/env bash
# utgard-remote.sh — run one ephemeral Utgård box on a build host of the fleet, over ssh.
#
#   utgard-remote.sh <host> --run <name> --image <img> [--ttl 2h] [--image-rm] [--keep-on-fail] -- "<command>"
#   utgard-remote.sh <host> --status <name>
#   utgard-remote.sh <host> --rm <name> [--image <img>]
#   utgard-remote.sh <host> --cleanup-check
#   utgard-remote.sh --version
#
# The host is read from the fleet registry ($YMIR_HOME/hodd/data/fleet.json) and MUST say
# `builds: true` — a hand (the phone) and the heart are never build hosts. A run is ONE
# labelled container: `--label utgard.run=<name> --label utgard.ttl=<ttl>` — so the cleanup
# finds exactly ours and nobody else's. Delete by name/label; never a global prune.
#
# The work is harvested first: on success the container is removed (--image-rm also removes
# the image we pulled); on failure the container is KEPT for inspection and copy-out
# (`docker exec`/`docker cp`), then `--rm` removes it — pass --keep-on-fail only to make the
# keep explicit (it is the default). Before you rm: your work is pushed or copied out and
# `git status --porcelain` + `git log @{u}..` are empty (docs/features/utgard-boxes.md,
# "keep the work: the delete-order law").
# card:
#   id: utgard-remote
#   name: Utgård's far door
#   does: run one ephemeral, labelled container on a build host of the fleet over ssh; keeps it on failure, removes it on success; proves the cleanup
#   when: a big build must leave the phone and the heart; sending it to a host whose fleet row says builds: true
#   run: bin/forge/utgard-remote.sh <host> [--ssh <alias>] --run <name> --image <img> -- "<command>"
#   effect: write, network
#   test: bin/forge/tests/test_utgard_remote.sh
# end card
set -u
VERSION="1.0.0"
usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; }
say() { printf '%s\n' "$*"; }
die() { say "utgard-remote: $*" >&2; exit "${2:-1}"; }

[ "${1:-}" = "--version" ] && { say "utgard-remote $VERSION"; exit 0; }
[ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ] && { usage; exit 0; }
[ "$#" -ge 1 ] || { usage; exit 2; }
HOST="$1"; shift
SSH_HOST="$HOST"
if [ "${1:-}" = "--ssh" ]; then SSH_HOST="${2:?--ssh needs an ssh alias}"; shift 2; fi
[ "$#" -ge 1 ] || { usage; exit 2; }

# The operator home comes through the ONE resolver (Rule 07) — never a guessed default.
_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$_HERE/../vault/hoard-lib.sh"
ymir_home_root YMIR_HOME_DIR
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10)

remote() { ssh "${SSH_OPTS[@]}" "$SSH_HOST" "$@"; }

# the host must be a build host in the registry (never a hand, never the heart)
builds="$(python3 - "$YMIR_HOME_DIR/hodd/data/fleet.json" "$HOST" <<'PY' 2>/dev/null
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    v = (d.get("hosts") or {}).get(sys.argv[2]) or {}
    print("true" if v.get("builds") is True else ("false" if v else "unknown"))
except Exception:
    print("unknown")
PY
)"
case "$builds" in
    true) ;;
    false) die "refused: $HOST is in the fleet registry with builds: false — a hand or a heart never builds" 3 ;;
    *) die "refused: $HOST is not a build host in the fleet registry ($YMIR_HOME_DIR/hodd/data/fleet.json)" 3 ;;
esac

ACTION="${1:-}"; shift || true
case "$ACTION" in
    --cleanup-check)
        say "cleanup check on $HOST (every line must be empty):"
        out="$(remote 'rc=0
for d in "ps -a --format {{.Names}}" "volume ls --format {{.Name}}" "network ls --format {{.Name}}" "images --format {{.Repository}}:{{.Tag}}"; do
  o=$(docker $d) || { rc=$?; continue; }
  printf "%s\n" "$o" | grep -iE "^utgard-" || true
done
ls /tmp 2>/dev/null | grep -iE "^utgard-" || true
exit $rc' 2>/dev/null)"; prc=$?
        if [ "$prc" -ne 0 ]; then say "  could not run the cleanup check on $HOST (remote exit $prc)"; exit "$prc"; fi
        if [ -z "$out" ]; then say "  clean"; exit 0; fi
        say "$out"; exit 1 ;;
    --status)
        NAME="${1:?--status needs <name>}"
        remote "docker ps -a --filter label=utgard.run=$NAME --format '{{.Names}} {{.Status}} {{.Image}}'; docker exec utgard-$NAME true 2>/dev/null && echo 'up' || echo 'not running'" || exit 1
        exit 0 ;;
    --rm)
        NAME="${1:?--rm needs <name>}"
        IMG=""
        [ "${2:-}" = "--image" ] && IMG="${3:?--image needs a tag}"
        remote "docker rm -f utgard-$NAME 2>/dev/null || true; [ -n '$IMG' ] && docker rmi '$IMG' 2>/dev/null || true; true"
        say "removed utgard-$NAME on $HOST"
        exit 0 ;;
    --run)
        NAME="${1:?--run needs <name>}"; shift
        IMG=""; TTL="2h"; IMG_RM=0; CMD=""
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --image) IMG="${2:?}"; shift 2 ;;
                --ttl) TTL="${2:?}"; shift 2 ;;
                --image-rm) IMG_RM=1; shift ;;
                --keep-on-fail) shift ;;
                --) shift; CMD="$*"; break ;;
                *) die "unknown option $1" 2 ;;
            esac
        done
        [ -n "$IMG" ] || die "--run needs --image <img>" 2
        [ -n "$CMD" ] || die "--run needs -- '<command>'" 2
        say "run $NAME on $HOST (image $IMG, ttl $TTL)"
        remote "docker run -d --name utgard-$NAME --label utgard.run=$NAME --label utgard.ttl=$TTL --label utgard.host=$HOST $IMG sleep infinity" >/dev/null || die "could not start the container on $HOST"
        q="$(printf '%q' "$CMD")"
        remote "docker exec utgard-$NAME sh -lc $q"
        rc=$?
        if [ "$rc" -eq 0 ]; then
            remote "docker rm -f utgard-$NAME >/dev/null 2>&1; true"
            [ "$IMG_RM" = 1 ] && remote "docker rmi $IMG >/dev/null 2>&1; true"
            say "utgard-remote: run $NAME ok — container removed$( [ "$IMG_RM" = 1 ] && echo ', image removed')"
            exit 0
        fi
        say "utgard-remote: run $NAME FAILED (exit $rc) — container utgard-$NAME is KEPT for inspection on $HOST"
        say "  copy out:  ssh $SSH_HOST 'docker cp utgard-$NAME:/path /tmp/out'   then   scp $SSH_HOST:/tmp/out ."
        say "  remove:    $0 $HOST --rm $NAME$( [ "$IMG_RM" = 1 ] && echo " --image $IMG")"
        exit "$rc" ;;
    *)
        usage; exit 2 ;;
esac
