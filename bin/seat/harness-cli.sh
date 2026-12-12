#!/usr/bin/env bash
# card:
#   id: harness-cli
#   does: the harness CLIs on this seat (and every seat) — version, newest, the road each came by — and their update
#   when: update claude code, codex, opencode, hermes or pi; which harness version is on which seat; harness update
#   run: bin/seat/harness-cli.sh versions --json
#   effect: read, write, network
#   test: bin/seat/tests/test_harness_cli.sh
#   reason: no door reported or updated the harness CLIs themselves; harness-kind resolves adapters, harness-extensions-install seats extensions, hermes-ensure installs one harness
# end card
# harness-cli.sh — the harness CLIs on this seat: which version, the newest, by which road it came, and the update.
#
#   harness-cli.sh versions [--json]          every harness the descriptors name with a `cli:` block, on THIS seat
#   harness-cli.sh update <harness>           update one through the road it was installed by
#   harness-cli.sh seats [--json]             every seat of the fleet, each answering `versions --json` over the road
#   harness-cli.sh update <harness> --seat <name>   the same update, run on that seat over the road
#
# ONE ROAD PER INSTALL (plan 259 §15.9, track C item 5). A harness is updated by the road that put it there,
# never a second one beside it: a mise tool by `mise upgrade <tool>`, an npm package by `npm i -g <pkg>@latest`,
# anything else by the harness's own updater (`claude update`, `hermes update`, …). The road is read from where
# the binary REALLY lives (a mise shim, the npm prefix, or neither), and the commands come from the harness
# descriptors (.agents/harnesses/<name>.yaml `cli:`), so this file names no harness. pi is found through the
# house's one pi resolver (bin/model/catalog.sh --which-pi), never a bare `command -v pi` (that is the door).
#
# Another seat is reached through bin/fleet/road-lib.sh (the fleet registry names the seats) and runs ITS OWN
# pinned copy of this door; a seat whose runtime is older than this door says so instead of guessing.
#
# Exit: 0 ok · 1 a refusal or a failed update · 2 usage.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
DESC="${YMIR_HARNESS_DESCRIPTORS:-$ROOT/.agents/harnesses}"
TIMEOUT="${YMIR_HARNESS_CLI_TIMEOUT:-12}"

usage() { sed -n '/^# harness-cli.sh —/,/--seat <name>/p' "$0" | sed 's/^# \{0,1\}//'; }

# descriptors -> name, binary, version_cmd, self_update, npm, mise, label (separated by \x1f, so an empty field stays
# empty) per harness with a cli: block
descriptors() {
  python3 - "$DESC" <<'PY'
import glob, os, sys
try:
    import yaml
except ImportError:
    sys.exit("harness-cli: python3 yaml is missing")
for f in sorted(glob.glob(os.path.join(sys.argv[1], "*.yaml"))):
    try:
        d = yaml.safe_load(open(f)) or {}
    except Exception:
        continue
    c = d.get("cli")
    if not isinstance(c, dict):
        continue
    row = [d.get("name", ""), d.get("binary", ""), c.get("version", ""), c.get("self_update", ""),
           c.get("npm", ""), c.get("mise", ""), c.get("label", d.get("name", ""))]
    print("\x1f".join(str(x or "") for x in row))
PY
}

npm_prefix() { npm prefix -g 2>/dev/null; }

# where <name> <binary> -> the real path of the binary this seat runs (pi through the house's resolver)
where_bin() {
  local name="$1" bin="$2" p=""
  if [ "$name" = pi ] && [ -x "$ROOT/bin/model/catalog.sh" ]; then
    p="$(bash "$ROOT/bin/model/catalog.sh" --which-pi 2>/dev/null | sed -n 's/^ *"\([^"]*\)","[^"]*","[^"]*" *$/\1/p' | head -1)"
  fi
  [ -n "$p" ] || p="$(command -v "$bin" 2>/dev/null || true)"
  # pi's DOOR (~/.pi/agent/bin/pi, bin/seat/pi-door.sh) is a script in front of the real binary: the road is the
  # binary's, so look past the door to the next pi on PATH.
  if [ -n "$p" ] && head -c 200 "$p" 2>/dev/null | grep -q 'pi-door.sh'; then
    local door q
    door="$(readlink -f "$p")"
    while IFS= read -r q; do
      [ "$(readlink -f "$q")" = "$door" ] && continue
      head -c 200 "$q" 2>/dev/null | grep -q 'pi-door.sh' && continue
      p="$q"; break
    done < <(type -ap "$bin" 2>/dev/null)
  fi
  printf '%s' "$p"
}

# road <path> <mise-tool> <npm-pkg> -> mise | npm | self | absent
road_of() {
  local p="$1" mtool="$2" pkg="$3" real pre
  [ -n "$p" ] || { printf absent; return; }
  real="$(readlink -f "$p" 2>/dev/null || printf '%s' "$p")"
  if [ -n "$mtool" ] && { [ "$(basename "$real")" = mise ] || [[ "$real" == */mise/installs/* ]]; }; then printf mise; return; fi
  pre="$(npm_prefix)"
  if [ -n "$pkg" ] && [ -n "$pre" ] && [[ "$real" == "$pre"/* ]]; then printf npm; return; fi
  printf self
}

newest() {  # <road> <mise-tool> <npm-pkg>
  case "$1" in
    mise) timeout "$TIMEOUT" mise latest "$2" 2>/dev/null | tail -1 ;;
    npm) timeout "$TIMEOUT" npm view "$3" version 2>/dev/null | tail -1 ;;
    *) printf '' ;;
  esac
}

version_of() {  # <version cmd> <binary path> -> the first version-looking word it prints
  local cmd="$1" p="$2" out
  [ -n "$p" ] || return 0
  # the command names the binary by its bare name; run the path this seat resolved instead
  out="$(cd "$HOME" && timeout "$TIMEOUT" "$p" ${cmd#* } 2>&1 | head -3)"
  printf '%s' "$out" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?([.-][0-9A-Za-z]+)?' | head -1
}

json_str() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }

versions() {
  local fmt="${1:-}" rows=() name bin vcmd selfu pkg mtool label p road have want
  while IFS=$'\x1f' read -r name bin vcmd selfu pkg mtool label; do
    [ -n "$name" ] || continue
    p="$(where_bin "$name" "$bin")"
    road="$(road_of "$p" "$mtool" "$pkg")"
    have=""; want=""
    if [ "$road" != absent ]; then
      have="$(version_of "$vcmd" "$p")"
      want="$(newest "$road" "$mtool" "$pkg")"
    fi
    rows+=("$name"$'\x1f'"$label"$'\x1f'"$road"$'\x1f'"$p"$'\x1f'"$have"$'\x1f'"$want"$'\x1f'"$(update_cmd "$road" "$bin" "$selfu" "$pkg" "$mtool")")
  done < <(descriptors)
  if [ "$fmt" = --json ]; then
    printf '{"seat":%s,"harnesses":[' "$(json_str "${YMIR_HOST:-$(hostname -s 2>/dev/null)}")"
    local first=1 r
    for r in "${rows[@]}"; do
      IFS=$'\x1f' read -r name label road p have want upd <<<"$r"
      [ "$first" = 1 ] || printf ','
      first=0
      printf '{"name":%s,"label":%s,"road":%s,"path":%s,"version":%s,"newest":%s,"update":%s}' \
        "$(json_str "$name")" "$(json_str "$label")" "$(json_str "$road")" "$(json_str "$p")" \
        "$(json_str "$have")" "$(json_str "$want")" "$(json_str "$upd")"
    done
    printf ']}\n'
  else
    printf 'harnesses[%d]{name,road,version,newest}:\n' "${#rows[@]}"
    local r
    for r in "${rows[@]}"; do
      IFS=$'\x1f' read -r name label road p have want upd <<<"$r"
      printf '  "%s","%s","%s","%s"\n' "$name" "$road" "${have:-not known}" "${want:-not known}"
    done
  fi
}

update_cmd() {  # <road> <binary> <self_update> <npm-pkg> <mise-tool> -> the one command for that road
  case "$1" in
    mise) printf 'mise upgrade %s' "$5" ;;
    npm) printf 'npm install -g %s@latest' "$4" ;;
    self) [ -n "$3" ] && printf '%s' "$3" ;;
    *) printf '' ;;
  esac
}

update() {
  local want="$1" name bin vcmd selfu pkg mtool label p road cmd before after
  while IFS=$'\x1f' read -r name bin vcmd selfu pkg mtool label; do
    [ "$name" = "$want" ] || continue
    p="$(where_bin "$name" "$bin")"
    road="$(road_of "$p" "$mtool" "$pkg")"
    [ "$road" != absent ] || { printf 'harness-cli: %s is not installed on this seat — its install road is the operator\x27s\n' "$label" >&2; return 1; }
    cmd="$(update_cmd "$road" "$bin" "$selfu" "$pkg" "$mtool")"
    [ -n "$cmd" ] || { printf 'harness-cli: %s came by no road this door knows (no self_update in its descriptor)\n' "$label" >&2; return 1; }
    before="$(version_of "$vcmd" "$p")"
    printf 'harness-cli: %s %s by the %s road: %s\n' "$label" "${before:-?}" "$road" "$cmd"
    # shellcheck disable=SC2086
    (cd "$HOME" && timeout 600 $cmd) || { printf 'harness-cli: the update of %s failed (%s)\n' "$label" "$cmd" >&2; return 1; }
    after="$(version_of "$vcmd" "$(where_bin "$name" "$bin")")"
    printf 'harness-cli: %s %s -> %s\n' "$label" "${before:-?}" "${after:-?}"
    return 0
  done < <(descriptors)
  printf 'harness-cli: no harness named %s carries a cli: block in %s\n' "$want" "$DESC" >&2
  return 1
}

# seats [--json] — every OTHER seat answers through the road; this seat answers in place.
remote() {  # <seat> <user> <host> <args...>
  local seat="$1" user="$2" host="$3"; shift 3
  local -a opts=()
  # shellcheck disable=SC1091
  . "$ROOT/bin/fleet/road-lib.sh"
  road_ssh_opts opts
  "$(road_ssh_bin)" "${opts[@]}" -o BatchMode=yes -o ConnectTimeout=6 "${user:+$user@}$host" \
    "f=\$HOME/ymir-runtime/bin/seat/harness-cli.sh; if [ -x \"\$f\" ]; then \"\$f\" $*; else echo '{\"error\":\"this seat runs a Ymir older than harness-cli.sh\"}'; fi"
}

seats() {
  local fmt="${1:-}" self name user host first=1
  # shellcheck disable=SC1091
  . "$ROOT/bin/fleet/road-lib.sh"
  self="$(road_self)"
  printf '['
  printf '{"seat":%s,"self":true,"answer":%s}' "$(json_str "$self")" "$(versions --json)"
  while IFS=$'\x1f' read -r name user host; do
    [ -n "$name" ] && [ -n "$host" ] || continue
    out="$(timeout 40 bash -c "$(declare -f remote json_str); ROOT='$ROOT'; remote '$name' '$user' '$host' versions --json" 2>/dev/null | tail -1)"
    python3 -c 'import json,sys; json.loads(sys.argv[1])' "$out" 2>/dev/null || out="{\"error\":$(json_str "no answer over the road (${host})")}"
    printf ',{"seat":%s,"self":false,"answer":%s}' "$(json_str "$name")" "$out"
  done < <(road_seats heart,forge,dev 2>/dev/null)
  printf ']\n'
  [ "$fmt" = --json ] || true
}

case "${1-}" in
  -h|--help|"") usage; [ -n "${1-}" ] && exit 0 || exit 2 ;;
  versions) shift; versions "${1-}" ;;
  seats) shift; seats "${1-}" ;;
  update)
    shift
    h="${1-}"; [ -n "$h" ] || { usage; exit 2; }
    shift
    if [ "${1-}" = --seat ]; then
      s="${2-}"; [ -n "$s" ] || { usage; exit 2; }
      # shellcheck disable=SC1091
      . "$ROOT/bin/fleet/road-lib.sh"
      [ "$s" = "$(road_self)" ] && { update "$h"; exit $?; }
      row="$(road_seats heart,forge,dev 2>/dev/null | awk -F'\x1f' -v s="$s" '$1==s')"
      [ -n "$row" ] || { printf 'harness-cli: no seat named %s in the fleet registry\n' "$s" >&2; exit 1; }
      IFS=$'\x1f' read -r name user host <<<"$row"
      remote "$name" "$user" "$host" update "$h"
      exit $?
    fi
    update "$h" ;;
  *) usage; exit 2 ;;
esac
