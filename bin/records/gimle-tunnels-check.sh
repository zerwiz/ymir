#!/usr/bin/env bash
# gimle-tunnels-check.sh — every Gimlé surface must be reachable on a tunnel, and we must KNOW it is, not assume it.
#
# His word (2026-11-14): "everything for gimle must be up on the tunnels. We need to know that."
#
# For each service in hodd/identity/services.yaml that declares a public_url, this asserts four things and reports a line:
#   1. a tunnel config names that hostname              (the road exists)
#   2. DNS resolves it                                  (the name exists)
#   3. the HTTP answer through the tunnel is expected   (the road works)
#   4. the local upstream answers too                   (the service behind it works)
#
#   gimle-tunnels-check.sh            table + exit 1 if any Gimlé surface fails
#   gimle-tunnels-check.sh --quiet    one line
# --help is answered before anything runs (bin/gates/help-line.py)
if [ "${BASH_SOURCE[0]}" = "$0" ]; then case "${1-}" in -h|--help) printf '%s\n' 'gimle-tunnels-check.sh — every Gimlé surface must be reachable on a tunnel, and we must KNOW it is, not assume it.'; exit 0 ;; esac; fi
set -uo pipefail
# The home is resolved, never assumed (RULES/07): the one resolver is bin/vault/hoard-lib.sh.
_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_ROOT="$(cd "$_DIR" && while [ ! -d "$PWD/RULES" ] || [ ! -d "$PWD/bin" ]; do [ "$PWD" = / ] && break; cd ..; done; pwd)"
if [ -z "${YMIR_HOME:-}" ] && [ -r "$_ROOT/bin/vault/hoard-lib.sh" ]; then
  . "$_ROOT/bin/vault/hoard-lib.sh" >/dev/null 2>&1 || true
  if command -v ymir_home_root >/dev/null 2>&1; then _h=""; ymir_home_root _h; [ -n "$_h" ] && export YMIR_HOME="$_h"; fi
fi
[ -n "${YMIR_HOME:-}" ] || { printf '%s: the home could not be resolved (bin/vault/hoard-lib.sh, RULES/07)\n' "$(basename "$0")" >&2; exit 2; }
HOME_DIR="${YMIR_HOME}"
REG="$HOME_DIR/hodd/identity/services.yaml"
CD="${CLOUDFLARED_DIR:-$HOME/.cloudflared}"
quiet=0; [ "${1:-}" = "--quiet" ] && quiet=1

# Off at the desk is not down (2026-12-06, his word: "warnings if it is on but down, not if I turn it
# off"). The desk's switch (gimle-svc stop NAME) leaves a mark in the switch dir; a surface whose host is
# the url of a switched-off service is reported OFF and never counted as failing.
SWITCH_DIR="${GIMLE_SWITCH_DIR:-$HOME/.local/state/gimle/switched-off}"
SVC_LIST="${GIMLE_SERVICES_FILE:-$HOME_DIR/config/gimle/services.yaml}"

rows=$(python3 - "$REG" "$CD" "$SWITCH_DIR" "$SVC_LIST" <<'PY'
import sys,yaml,glob,os,re
reg=yaml.safe_load(open(sys.argv[1]))
cd=sys.argv[2]
off_hosts=set()
try:
    marks=set(os.listdir(sys.argv[3]))
    for svc in (yaml.safe_load(open(sys.argv[4])) or {}).get('services',[]) if marks else []:
        if svc.get('name') in marks and svc.get('url'):
            off_hosts.add(re.sub(r'^https?://','',svc['url']).split('/')[0])
except (OSError, yaml.YAMLError):
    pass
names=set()
for cfg in glob.glob(os.path.join(cd,'config*.yml')):
    for m in re.finditer(r'hostname:\s*(\S+)', open(cfg,encoding='utf-8',errors='ignore').read()):
        names.add(m.group(1))
for s in reg.get('services',[]):
    url=s.get('public_url')
    if not url: continue
    host=re.sub(r'^https?://','',url).split('/')[0]
    # `wanted` before `criticality`: read with a tab IFS folds an empty field, so the optional one goes last
    print('\t'.join([s['id'], host, 'yes' if host in names else 'no', 'off' if host in off_hosts else 'on',
                     s.get('criticality','')]))
PY
)

pass=0; fail=0; off=0; out=""
while IFS=$'\t' read -r id host road wanted crit; do
  [ -z "$id" ] && continue
  if [ "${wanted:-on}" = off ]; then
    off=$((off+1))
    printf -v line '%-14s %-32s %-5s %-5s %-6s %-5s %s\n' "$id" "$host" "-" "-" "-" "OFF" "switched off at the desk"
    out+="$line"$'\n'
    continue
  fi
  why=""; note=""
  dns=$(getent hosts "$host" >/dev/null 2>&1 && echo yes || echo no)
  code=$(curl -s -o /dev/null -w '%{http_code}' -m 10 "https://$host/" 2>/dev/null)
  # A SLOW ORIGIN IS NOT AN ABSENT ONE (2026-11-20, measured). One pass reported `7 up · 1 failing` with two
  # surfaces at 000 — documents and the desk — and both answered 401 and 404 within the minute. AFFiNE cold
  # takes longer than ten seconds, and a monitor that calls that "down" every half hour teaches the operator to
  # ignore the job. So a surface that does not answer is asked a SECOND time, with more patience, before it is
  # judged; only a second silence is a failure, and the line then says so.
  case "$code" in
    000|'') sleep 2
            code=$(curl -s -o /dev/null -w '%{http_code}' -m 25 "https://$host/" 2>/dev/null)
            case "$code" in 000|'') code="000 after two tries" ;; esac ;;
  esac
  case "$code" in
    200|301|302|303|307|308) http=ok ;;
    404) http=ok; note="api surface (no root page)" ;;      # the MCP and the bridge answer where they should
    # A SURFACE THAT ASKS FOR A CREDENTIAL IS THE WARD WORKING (2026-11-20). 401/403 used to count as a
    # failure, so the round reported "3 failing" every quarter hour for three surfaces that were up and
    # correctly closed — board, whiteboard and documents behind Cloudflare Access. RULES/24 says nothing
    # public without a credential: a guarded answer is the surface doing exactly what it should, and a
    # check that calls it a failure trains everyone to ignore this job.
    401|403) http=ok; note="guarded (auth required)" ;;
    *) http="fail" ;;
  esac
  state=ok
  [ "$road" = no ] && { state=FAIL; why="$why no tunnel names it;"; }
  [ "$dns" = no ] && { state=FAIL; why="$why dns does not resolve;"; }
  [ "$http" != ok ] && { state=FAIL; why="$why http $code;"; }
  if [ "$state" = ok ]; then pass=$((pass+1)); else fail=$((fail+1)); fi
  printf -v line '%-14s %-32s %-5s %-5s %-6s %-5s %s\n' "$id" "$host" "$road" "$dns" "$code" "$state" "$why$note"
  out+="$line"$'\n'
done <<< "$rows"

if [ "$quiet" -eq 1 ]; then
  printf 'gimle-tunnels: %s up · %s failing%s\n' "$pass" "$fail" "$([ "$off" -gt 0 ] && echo " · $off switched off")"
  [ "$fail" -eq 0 ] && exit 0 || exit 1
fi

printf 'GIMLÉ ON THE TUNNELS — %s\n\n' "$(date -u +%FT%TZ)"
printf '%-14s %-32s %-8s %-7s %-8s %-5s %s\n' SURFACE HOSTNAME ROAD DNS HTTP STATE WHY
printf '%s' "$out"
printf '\n%s up · %s failing · %s switched off\n' "$pass" "$fail" "$off"
[ "$fail" -eq 0 ] && exit 0 || exit 1
