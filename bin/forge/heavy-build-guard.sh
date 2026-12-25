#!/usr/bin/env bash
# heavy-build-guard.sh — a heavy build (Gradle, Tauri, Next) never runs on a machine that is not a
# build host, never two at a time, and never without memory headroom (plan 462).
#
# WHY. On 2026-12-16 two Android Gradle builds ran side by side on the heart (11 GiB), pinned the
# terminal server's memory and drove the load to 25–32; both errands had to be stopped. The heart's
# fleet row says builds: false, and nothing read it before a Gradle daemon started.
#
#   heavy-build-guard.sh check --command "<bash command>"   PreToolUse form: exit 2 refuses, reason on stderr
#   heavy-build-guard.sh hook                              PreToolUse form reading a JSON payload (tool_input.command) on stdin
#   heavy-build-guard.sh run [--name LABEL] -- <command…>   the allowed road on a build host: headroom, then one lane
#   heavy-build-guard.sh host                               this machine's verdict, one line
#   heavy-build-guard.sh --version | --help
#
# What counts as heavy: `gradlew` or `gradle` with any task (not --stop/--version/--status),
# `tauri build`, `next build`. Anything else passes untouched.
#
# The verdicts:
#   · this machine's fleet row says builds: false (the heart, a hand) → refused; the message names
#     the road: bin/forge/utgard-apk.sh for an APK, bin/forge/utgard-remote.sh for anything else;
#   · a build host, the command not under `heavy-build-guard.sh run` or `heavy-slot.sh run` → refused,
#     with the wrapped command to run instead (one build at a time is the lane's job);
#   · a build host with less than YMIR_BUILD_MIN_FREE_MB of MemAvailable → refused (run) or warned;
#   · no fleet row for this machine (a fresh install) → allowed: the guard never stops what it cannot judge.
#
# Configuration (Rule 07 — one documented default each):
#   YMIR_BUILD_MIN_FREE_MB   memory headroom a heavy build needs (default 4096)
#   YMIR_BUILD_GUARD         `off` turns the guard off for this process (the operator's own switch)
#   YMIR_FLEET_REGISTRY      the registry (default $YMIR_HOME/hodd/data/fleet.json)
#   YMIR_THIS_HOST           this machine's row name (default: hostname -s, lower case)
#   YMIR_MEMINFO             the meminfo file (default /proc/meminfo; tests point it elsewhere)
#
# Exit: check: 0 allow · 2 refuse.  run: the command's own code · 3 refused.  64 usage (never 2,
#       which a pre-tool seam reads as a refusal).
# card:
#   id: heavy-build-guard
#   name: the heavy-build guard
#   does: refuse Gradle, Tauri and Next builds on a machine whose fleet row says builds false, and on a build host demand one lane and memory headroom
#   when: before any heavy build; wired into the PreToolUse seam so an agent's gradlew on the heart is refused
#   run: bin/forge/heavy-build-guard.sh check --command "./gradlew assembleRelease"
#   effect: read
#   test: bin/forge/tests/test_heavy_build_guard.sh
#   reason: heavy-slot counts lanes but does not know which machines may build or what a heavy build is; build-nice lowers priority but still builds on the heart
# end card
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac; fi
set -uo pipefail
VERSION="1.0.0"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MIN_FREE="${YMIR_BUILD_MIN_FREE_MB:-4096}"
case "$MIN_FREE" in ''|*[!0-9]*) MIN_FREE=4096 ;; esac

# builds field of this machine's row: true | false | unknown
host_builds() {
    local home="" reg
    if [ -z "${YMIR_FLEET_REGISTRY:-}" ]; then
        if [ -r "$HERE/../vault/hoard-lib.sh" ]; then
            # shellcheck disable=SC1091
            . "$HERE/../vault/hoard-lib.sh" 2>/dev/null && ymir_home_root home 2>/dev/null
        fi
        home="${home:-${YMIR_HOME:-}}"
    fi
    reg="${YMIR_FLEET_REGISTRY:-${home:+$home/hodd/data/fleet.json}}"
    [ -n "$reg" ] && [ -r "$reg" ] || { echo unknown; return; }
    python3 -I - "$reg" "${YMIR_THIS_HOST:-$(hostname -s 2>/dev/null | tr 'A-Z' 'a-z')}" <<'PY' 2>/dev/null || echo unknown
import json, sys
try:
    row = (json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2])
except Exception:
    row = None
if not isinstance(row, dict) or not isinstance(row.get("builds"), bool):
    print("unknown")
else:
    print("true" if row["builds"] else "false")
PY
}

mem_free_mb() {
    awk '/^MemAvailable:/{print int($2/1024); f=1} END{if(!f) print ""}' "${YMIR_MEMINFO:-/proc/meminfo}" 2>/dev/null
}

# <command text> → prints the heavy build it found (gradle|tauri|next), nothing when none
heavy_kind() {
    python3 -I - "$1" <<'PY' 2>/dev/null
import re, shlex, sys
QUIET = {"--stop", "--version", "-v", "--status", "--help", "-h", "tasks", "help"}
PREFIX = {"sudo", "env", "nice", "ionice", "time", "exec", "nohup", "command", "stdbuf", "chrt"}
WITH_ARG = {"timeout": 1, "flock": 1, "taskset": 1}
RUNNERS = {"npx", "pnpm", "pnpx", "yarn", "bunx", "bun", "cargo", "npm"}

def kind_of(seg, depth=0):
    i = 0
    while i < len(seg):
        w = seg[i]
        b = w.rsplit("/", 1)[-1]
        if "=" in w and not w.startswith("-") and w.split("=", 1)[0].isidentifier():
            i += 1; continue
        if b in PREFIX:
            i += 1
            while i < len(seg) and seg[i].startswith("-"):
                i += 1
            continue
        if b in WITH_ARG:
            i += 1
            while i < len(seg) and seg[i].startswith("-"):
                i += 1
            i += WITH_ARG[b]; continue
        if b in ("heavy-slot.sh", "heavy-build-guard.sh", "build-nice.sh"):
            # a lane or a nice wrapper runs what follows `--`: judge that
            if "--" in seg[i + 1:]:
                i = seg.index("--", i + 1) + 1; continue
            return None
        if b in ("bash", "sh", "zsh") and depth < 3:
            for j in range(i + 1, len(seg)):
                if seg[j] in ("-c", "-lc", "-ic") and j + 1 < len(seg):
                    return scan(seg[j + 1], depth + 1)
            return None
        if b in RUNNERS:
            i += 1
            if b == "npm" or (b in ("pnpm", "yarn", "bun") and i < len(seg) and seg[i] in ("run", "exec", "dlx")):
                if b == "npm":
                    return None
                i += 1
            continue
        if b in ("gradlew", "gradle", "gradlew.bat"):
            rest = seg[i + 1:]
            return "gradle" if rest and not any(r in QUIET for r in rest) else None
        if b == "tauri":
            return "tauri" if "build" in seg[i + 1:i + 3] else None
        if b == "next":
            return "next" if seg[i + 1:i + 2] == ["build"] else None
        return None
    return None

HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")

def strip_heredocs(text):
    # a heredoc's body is data handed to a program (a script written to a file, a payload sent over
    # ssh), not a command line of this shell: it is never scanned
    out, ends = [], []
    for line in text.split("\n"):
        if ends:
            if line.strip() == ends[0]:
                ends.pop(0)
            continue
        out.append(line)
        ends.extend(m.group(2) for m in HEREDOC.finditer(line))
    return "\n".join(out)

def scan(text, depth=0):
    text = strip_heredocs(text).replace("\n", " ; ")
    try:
        lx = shlex.shlex(text, posix=True, punctuation_chars=True)
        lx.whitespace_split = True
        words = list(lx)
    except ValueError:
        words = text.split()
    segs, cur = [], []
    for w in words:
        if w and set(w) <= set(";&|()"):
            segs.append(cur); cur = []
        else:
            cur.append(w)
    segs.append(cur)
    for seg in segs:
        k = kind_of(seg, depth)
        if k:
            return k
    return None

k = scan(sys.argv[1])
if k:
    print(k)
PY
}

wrapped() {  # the command already walks the lane road
    case "$1" in *heavy-build-guard.sh\ run*|*heavy-slot.sh\ run*) return 0 ;; esac
    return 1
}

refuse_text() {  # <kind> <builds>
    if [ "$2" = false ]; then
        printf 'refused: a %s build does not run on this machine — its fleet row says builds: false (plan 462).\n' "$1"
        printf 'Build it on a build host in an ephemeral box:\n'
        printf '  an APK:      bin/forge/utgard-apk.sh <build-host> --ssh <alias> --repo <owner/name> --ref <tag> --app <label>\n'
        printf '  anything:    bin/forge/utgard-remote.sh <build-host> --run <name> --image <img> -- "<command>"\n'
    else
        printf 'refused: a %s build runs one at a time — wrap it: bin/forge/heavy-build-guard.sh run -- <command>\n' "$1"
    fi
}

# the house's pre-tool seams call every check as `<check> --command <text>`, or `hook` with a
# JSON payload (tool_input.command) on stdin (Codex, Cursor)
if [ "${1-}" = "hook" ]; then
    text="$(python3 -I -c 'import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if not isinstance(d, dict):
    sys.exit(0)
ti = d.get("tool_input") or d.get("input")
cmd = ti.get("command") if isinstance(ti, dict) else None
if not isinstance(cmd, str):
    cmd = d.get("command")
if isinstance(cmd, str):
    sys.stdout.write(cmd)' 2>/dev/null)"
    set -- check --command "$text"
fi
[ "${1-}" = "--command" ] && set -- check "$@"
case "${1-}" in
    --version) echo "heavy-build-guard $VERSION"; exit 0 ;;
    host)
        b="$(host_builds)"; m="$(mem_free_mb)"
        printf 'builds=%s mem_available_mb=%s min_free_mb=%s\n' "$b" "${m:-?}" "$MIN_FREE"; exit 0 ;;
    check)
        shift; text=""
        while [ $# -gt 0 ]; do case "$1" in --command) text="${2-}"; shift 2 ;; *) shift ;; esac; done
        [ "${YMIR_BUILD_GUARD:-on}" = off ] && exit 0
        [ -n "$text" ] || exit 0
        command -v python3 >/dev/null 2>&1 || exit 0
        kind="$(heavy_kind "$text")"
        [ -n "$kind" ] || exit 0
        b="$(host_builds)"
        case "$b" in
            false) refuse_text "$kind" false >&2; exit 2 ;;
            true) wrapped "$text" && exit 0; refuse_text "$kind" true >&2; exit 2 ;;
            *) exit 0 ;;
        esac ;;
    run)
        shift; name=""
        while [ $# -gt 0 ]; do case "$1" in --name) name="${2-}"; shift 2 ;; --) shift; break ;; *) break ;; esac; done
        [ "$#" -gt 0 ] || { echo "usage: heavy-build-guard.sh run [--name LABEL] -- <command…>" >&2; exit 64; }
        if [ "${YMIR_BUILD_GUARD:-on}" != off ]; then
            b="$(host_builds)"
            [ "$b" = false ] && { refuse_text "${name:-heavy}" false >&2; exit 3; }
            m="$(mem_free_mb)"
            if [ -n "$m" ] && [ "$m" -lt "$MIN_FREE" ]; then
                printf 'refused: %s MiB available, a heavy build needs %s (YMIR_BUILD_MIN_FREE_MB)\n' "$m" "$MIN_FREE" >&2
                exit 3
            fi
        fi
        exec "$HERE/../heavy-slot.sh" run --name "${name:-$(basename "$1")}" -- "$@" ;;
    # 64, never 2: in a pre-tool seam 2 is a refusal, and a usage slip must never block the hall
    *) echo "usage: heavy-build-guard.sh check --command <text> | run -- <command…> | host" >&2; exit 64 ;;
esac
