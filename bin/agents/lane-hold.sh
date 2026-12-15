#!/usr/bin/env bash
# lane-hold.sh — a capped model lane HOLDS the errand instead of killing it (plan 437).
#
# The lane state lives in bin/model/catalog.sh (`--lane-state`, `--lane-set`,
# `--lane-refusal`). This door owns the queue those states feed:
#
#   lane-hold.sh check <harness> <model>     exit 0 when the lane is open, 3 when capped/absent
#   lane-hold.sh hold <id> <lane> <until> <detail> --kind start|spawn --cwd <dir> -- <argv...>
#   lane-hold.sh release [--dry-run]         start every held errand whose lane is open
#   lane-hold.sh list                        every held errand, TOON
#   lane-hold.sh show <id>                   one held record, TOON
#   lane-hold.sh drop <id>                   forget one held record (no process touched)
#   lane-hold.sh probe <lane> <pane> <backend>  read a pane and record a cap refusal (0 recorded, 1 not)
#
# A held errand is one file at <home>/state/held/<id>, carrying the reset time and the exact
# argv that starts it again. The helm is told ONCE through the durable wake queue
# (bin/seat/seat-wake.sh <id> held), and the Nornir row bin/time/nornir-job-held-lanes.sh
# releases it when a lane opens.
#
# Exit: 0 ok · 2 usage · 3 lane blocked (check only) · 1 fault.
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'lane-hold.sh — a capped model lane holds the errand instead of killing it (plan 437).'; exit 0 ;; esac; fi
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
CATALOG="$ROOT/bin/model/catalog.sh"

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$ROOT/bin/vault/hoard-lib.sh" "$SCRIPT_DIR/../vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
  unset _c
fi
STATE=""
if command -v hoard_state_dir >/dev/null 2>&1; then hoard_state_dir STATE 2>/dev/null || true; fi
if [ -z "$STATE" ]; then
  _h=""
  command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root _h 2>/dev/null || true
  STATE="${YMIR_STATE_DIR:-${BROKK_STATE_OVERRIDE:-${_h:+$_h/state}}}"
  unset _h
fi
HELD="$STATE/held"

usage() {
  sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
}

cmd="${1:-}"
case "$cmd" in
  -v|-V|--version) printf '%s\n' "1.0.0"; exit 0 ;;
  -h|--help|"") usage; exit 0 ;;
esac
shift || true

_lane_for() {  # <harness> <model>
  "$CATALOG" --lane-of "${1-}" "${2-}" 2>/dev/null || printf '%s' "${1:-unknown}"
}

check_cmd() {
  local harness="${1-}" model="${2-}" lane
  [ -n "$harness" ] || { printf 'error: lane-hold.sh check <harness> <model>\n' >&2; exit 2; }
  lane="$(_lane_for "$harness" "$model")"
  if "$CATALOG" --lane-open "$lane" >/dev/null 2>&1; then
    printf 'lane_check[1]{lane,state}:\n  "%s","open"\n' "$lane"
    return 0
  fi
  "$CATALOG" --lane-state "$lane" | sed '1s/^/lane_check: /'
  return 3
}

hold_cmd() {
  local id="${1-}" lane="${2-}" until="${3-}" detail="${4-}"
  [ -n "$id" ] && [ -n "$lane" ] || { printf 'error: lane-hold.sh hold <id> <lane> <until> <detail> --kind start|spawn --cwd <dir> -- <argv...>\n' >&2; exit 2; }
  shift 4 || true
  local kind="" cwd="" argv=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --kind) kind="${2-}"; shift 2 ;;
      --cwd) cwd="${2-}"; shift 2 ;;
      --) shift; argv=("$@"); break ;;
      *) printf 'error: unknown hold flag %s\n' "$1" >&2; exit 2 ;;
    esac
  done
  [ "${#argv[@]}" -gt 0 ] || { printf 'error: hold needs the argv that starts the errand after --\n' >&2; exit 2; }
  kind="${kind:-start}"
  cwd="${cwd:-$PWD}"
  mkdir -p "$HELD" || { printf 'error: cannot create %s\n' "$HELD" >&2; exit 1; }
  python3 - "$HELD/$id" "$id" "$lane" "$until" "$detail" "$kind" "$cwd" "${argv[@]}" <<'PY'
import datetime as dt, json, os, sys
path, ident, lane, until, detail, kind, cwd, *argv = sys.argv[1:]
rec = {
    "id": ident, "lane": lane, "state": "capped", "until": until, "detail": detail,
    "kind": kind, "cwd": cwd, "argv": argv,
    "held_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}
tmp = f"{path}.tmp.{os.getpid()}"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(rec, fh, indent=2)
    fh.write("\n")
os.replace(tmp, path)
PY
  # tell the helm ONCE (the durable wake queue; seat-wake keeps its own per-errand ledger)
  if [ -x "$ROOT/bin/seat/seat-wake.sh" ]; then
    bash "$ROOT/bin/seat/seat-wake.sh" "$id" held --why "lane $lane $([ "$until" = "-" ] && echo blocked || echo "capped until $until") — $detail" >/dev/null 2>&1 || true
  fi
  printf 'lane_held[1]{id,lane,until,detail,file}:\n  "%s","%s","%s","%s","%s"\n' \
    "$id" "$lane" "$until" "$detail" "$HELD/$id"
}

list_cmd() {
  mkdir -p "$HELD" 2>/dev/null || true
  python3 - "$HELD" <<'PY'
import json, os, sys
d = sys.argv[1]
rows = []
for name in sorted(os.listdir(d)) if os.path.isdir(d) else []:
    if name.endswith(".tmp") or ".tmp." in name:
        continue
    try:
        rec = json.load(open(os.path.join(d, name), encoding="utf-8"))
    except (OSError, ValueError):
        continue
    rows.append(rec)
print(f"held[{len(rows)}]{{id,lane,until,detail}}:")
for r in rows:
    print("  " + ",".join(json.dumps(str(r.get(k, "")), ensure_ascii=False) for k in ("id", "lane", "until", "detail")))
PY
}

show_cmd() {
  local id="${1-}"
  [ -n "$id" ] || { printf 'error: lane-hold.sh show <id>\n' >&2; exit 2; }
  [ -f "$HELD/$id" ] || { printf 'error: no held errand %s\n' "$id" >&2; exit 1; }
  python3 - "$HELD/$id" <<'PY'
import json, sys
r = json.load(open(sys.argv[1], encoding="utf-8"))
print("held[1]{id,lane,until,detail,kind,cwd}:")
print("  " + ",".join(json.dumps(str(r.get(k, "")), ensure_ascii=False) for k in ("id", "lane", "until", "detail", "kind", "cwd")))
print("  argv: " + " ".join(r.get("argv") or []))
PY
}

drop_cmd() {
  local id="${1-}"
  [ -n "$id" ] || { printf 'error: lane-hold.sh drop <id>\n' >&2; exit 2; }
  rm -f "$HELD/$id"
  printf 'held_dropped[1]{id}:\n  "%s"\n' "$id"
}

probe_cmd() {
  local lane="${1-}" pane="${2-}" backend="${3-}" text=""
  [ -n "$lane" ] && [ -n "$pane" ] || { printf 'error: lane-hold.sh probe <lane> <pane> <backend>\n' >&2; exit 2; }
  if [ "${YMIR_LANE_HOLD_PANE_DIR:-}" != "" ]; then
    text="$(cat "$YMIR_LANE_HOLD_PANE_DIR/$pane.log" 2>/dev/null || true)"
  elif [ "$backend" = tmux ]; then
    text="$(tmux capture-pane -p -t "$pane" -S -120 2>/dev/null || true)"
  else
    text="$({ herdr agent read "$pane" --source recent --lines 120 2>/dev/null || herdr pane read "$pane" 2>/dev/null; } || true)"
  fi
  [ -n "$text" ] || return 1
  YMIR_LANE_REFUSAL_TEXT="$text" "$CATALOG" --lane-refusal "$lane" --text - >/dev/null 2>&1
}

release_cmd() {
  local dry=0
  while [ $# -gt 0 ]; do
    case "$1" in --dry-run) dry=1; shift ;; *) shift ;; esac
  done
  mkdir -p "$HELD" 2>/dev/null || true
  local f rc=0 any=0
  for f in "$HELD"/*; do
    [ -f "$f" ] || continue
    case "$f" in *.tmp|*.tmp.*) continue ;; esac
    any=1
    local id lane until argv_json kind cwd lane_open before after out
    rc=0
    id="$(basename "$f")"
    eval "$(python3 - "$f" <<'PY'
import json, shlex, sys
try:
    r = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    r = {}
print("lane=" + shlex.quote(str(r.get("lane", ""))))
print("until=" + shlex.quote(str(r.get("until", ""))))
print("kind=" + shlex.quote(str(r.get("kind", "start"))))
print("cwd=" + shlex.quote(str(r.get("cwd", ""))))
print("argv_json=" + shlex.quote(json.dumps(r.get("argv") or [])))
PY
)"
    [ -n "$lane" ] || continue
    lane_open=0
    "$CATALOG" --lane-open "$lane" >/dev/null 2>&1 && lane_open=1
    [ "$lane_open" = 1 ] || continue
    before="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$f" 2>/dev/null || true)"
    if [ "$dry" = 1 ]; then
      printf 'held_release[1]{id,lane,action}:\n  "%s","%s","would start"\n' "$id" "$lane"
      continue
    fi
    out="$(python3 - "$argv_json" "$cwd" "$id" "$kind" <<'PY'
import json, os, subprocess, sys
argv = json.loads(sys.argv[1])
cwd, ident, kind = sys.argv[2], sys.argv[3], sys.argv[4]
if not argv:
    sys.exit(2)
env = dict(os.environ)
if kind == "start":
    env["YMIR_HELD_LABEL"] = ident
try:
    r = subprocess.run(argv, cwd=cwd or None, env=env)
except Exception as exc:
    print(exc, file=sys.stderr)
    sys.exit(1)
sys.exit(r.returncode)
PY
)" 2>&1 || rc=$?
    after="$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$f" 2>/dev/null || true)"
    if [ "${rc:-0}" = 0 ] && [ -n "$before" ] && [ "$before" = "$after" ]; then
      rm -f "$f"
      printf 'held_release[1]{id,lane,action}:\n  "%s","%s","started"\n' "$id" "$lane"
    else
      printf 'held_release[1]{id,lane,action}:\n  "%s","%s","not started (%s)"\n' "$id" "$lane" "$(printf '%s' "$out" | head -1 | tr '"' "'")"
      rc=1
    fi
    unset id lane until argv_json kind cwd before after out
  done
  [ "$any" = 1 ] || printf 'held[0]{id,lane,until,detail}:\n'
  return 0
}

case "$cmd" in
  check)   check_cmd "$@" ;;
  hold)    hold_cmd "$@" ;;
  release) release_cmd "$@" ;;
  list)    list_cmd ;;
  show)    show_cmd "$@" ;;
  drop)    drop_cmd "$@" ;;
  probe)   probe_cmd "$@" ;;
  *) printf 'error: unknown verb %s\n' "$cmd" >&2; usage >&2; exit 2 ;;
esac
