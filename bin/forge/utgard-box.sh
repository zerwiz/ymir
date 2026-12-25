#!/usr/bin/env bash
# utgard-box.sh — a whole computer for one run, outside the wall.
#
# `utgard` names the realm outside the wall. `utgard run` is the LOCKER: one
# sealed command, thirty seconds, gone. `utgard box` is the WORKSHOP: a durable
# computer an agent owns for the length of a run — its own root, its own clone,
# its own tools, its own vanishing point.
#
# Why it exists: a routine run used to have the operator's whole machine as its
# blast radius, sharing $HOME, the git identity and the rail key. A box shares
# none of them. It holds NO secret at all — the door holds the model credential
# and injects it, so a box that is fully compromised has nothing worth taking.
#
# Usage:
#   utgard-box.sh build [--tag T] [--pull]          # build the box image
#   utgard-box.sh new <name> [--repo P] [--ttl 4h] [--seal none|door|open]
#                            [--port 3000] [--factory-port 4601] [--budget N]
#                            [--lane L] [--model M] [--image T] [--label k=v]
#                            [--isolation container|microvm]   # microvm: a kernel of its own (kata or gVisor)
#                            [--no-harness]   (the agents are seated by default)
#   utgard-box.sh list                               # the estate, with time left
#   utgard-box.sh status <name>
#   utgard-box.sh enter <name> [-- <command…>]       # a shell, or one command
#   utgard-box.sh url <name>                         # the box's own door
#   utgard-box.sh seal <name> <none|door|open>       # re-seal a running box
#   utgard-box.sh pull <name> <path-in-box> [dest]   # bring the harvest home
#   utgard-box.sh stop <name> | start <name>
#   utgard-box.sh rm <name> [--keep-volume|--discard]  # refuses while the box holds unpulled commits
#   utgard-box.sh gc [--dry-run]                     # reclaim past-TTL boxes
#   utgard-box.sh estate                             # every live box, both doors, who answers
#   utgard-box.sh enter --all                        # the whole estate, one pane each
#   utgard-box.sh factory <name>                     # seat Smidja inside the box
#   utgard-box.sh harness <name> [--from DIR]        # seat the agents, skills, commands
#   utgard-box.sh run <name> -- <command…>           # one command, inside
#   utgard-box.sh revoke <name>                      # take the credential back now
#   utgard-box.sh probe [--repo P]                   # prove the laws; exit 1 when one is broken
#   utgard-box.sh --version
#
# The three laws a box carries, and defence of each:
#   1. No host credentials — no $HOME, no vault, no ssh key, no rail key.
#   2. One road out — the door, whose allowlist names the rail and the gateway.
#   3. A box is a record — labelled, timed, and reclaimed; never a stray.
#
# Exit: 0 ok · 1 error · 2 usage · 3 refused (a law would be broken).
set -u

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
SANDBOX="$ROOT/.agents/sandbox"
DOOR_PY="$SCRIPT_DIR/utgard-box-door.py"
PREFIX="${UTGARD_BOX_PREFIX:-utgard}"
TAG="${UTGARD_BOX_IMAGE:-utgard-box:latest}"
DOOR_PORT="${UTGARD_BOX_DOOR_PORT:-3128}"
URL_PORT_BASE="${UTGARD_BOX_PORT_BASE:-8800}"
# The doors' outward road. A box cannot reach a service on the host at all while
# the host firewall drops input from a bridge (ufw's default policy is DROP, and
# container->host is INPUT). So the doors share ONE named network, and the
# operator's firewall rule names that network's subnet and nothing else.
#
# The subnet is NOT written here: the engine allocates it, and the remedy line is
# read back from the network that actually exists. A literal in a script is a
# guess that goes stale on the next machine (Rule 07), and this project's own
# public-data ward refuses a private range anyway — rightly.
DOOR_NET="${UTGARD_BOX_DOOR_NET:-utgard-door-net}"
DOOR_SUBNET="${UTGARD_BOX_DOOR_SUBNET:-}"
RAIL_TARGET="${UTGARD_BOX_RAIL_TARGET:-host.docker.internal:8080}"
# The name a box uses for the rail. It means nothing outside the door: the door is
# what resolves it, and the door is what adds the credential.
BOX_RAIL_SCHEME="${UTGARD_BOX_RAIL_SCHEME:-http}"
BOX_RAIL_HOST="${UTGARD_BOX_RAIL_HOST:-rail:8080}"
BOX_RAIL_URL="${UTGARD_BOX_RAIL_URL:-$BOX_RAIL_SCHEME://$BOX_RAIL_HOST/v1}"
# The box's only proxy: the door, by the name the box knows it by.
BOX_PROXY_URL="$BOX_RAIL_SCHEME://door:$DOOR_PORT"
# A box has TWO doors (§11.1): the application it made, and the factory that made
# it. The second one is the observability system — one global visualizer cannot
# watch five boxes, so each box fronts its own.
FACTORY_PORT="${UTGARD_BOX_FACTORY_PORT:-4601}"
FACTORY_DIR="${UTGARD_BOX_FACTORY_DIR:-/box/factory}"
BUDGET_DEFAULT="${UTGARD_BOX_BUDGET:-0}"

usage() { sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; }

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
refuse() { printf 'refused: %s\n' "$*" >&2; exit 3; }

# --- the engine, resolved once (Rule 07) --------------------------------------
. "$SCRIPT_DIR/../fleet/ymir-platform.sh"
. "$SCRIPT_DIR/utgard-lib.sh"
ENGINE="$(ymir_container_engine)" || die "no container engine (docker/podman) reachable
help: install Docker or Podman, or set YMIR_CONTAINER_ENGINE to the one you use"

# --- naming: one name, one container, one volume, one road --------------------
cname()  { printf '%s-%s' "$PREFIX" "$1"; }
vname()  { printf '%s-%s-work' "$PREFIX" "$1"; }
nname()  { printf '%s-%s-net' "$PREFIX" "$1"; }
dname()  { printf '%s-%s-door' "$PREFIX" "$1"; }

valid_name() {
  case "$1" in
    ''|*[!a-zA-Z0-9_.-]*) return 1 ;;
    -*) return 1 ;;
  esac
  [ "${#1}" -le 40 ]
}

label() { "$ENGINE" inspect --format "{{ index .Config.Labels \"$2\" }}" "$1" 2>/dev/null; }

# A seal is what the kernel enforces, not what a label remembers: labels are
# immutable once a container exists, so the seal is READ from its attachments.
seal_of() {
  local nets
  nets="$("$ENGINE" inspect --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$1" 2>/dev/null)"
  case "$nets" in
    *"$(nname "${2:-}")"*) printf 'door' ;;
    *bridge*) printf 'open' ;;
    *) printf 'none' ;;
  esac
}

exists() { "$ENGINE" container inspect "$1" >/dev/null 2>&1; }
running() { [ "$("$ENGINE" inspect --format '{{.State.Running}}' "$1" 2>/dev/null)" = "true" ]; }

# The rail's key never enters a box. The DOOR holds it; this is the one read,
# through the vault door, and it never prints.
rail_key() {
  if [ -n "${UTGARD_BOX_KEY:-}" ]; then printf '%s' "$UTGARD_BOX_KEY"; return 0; fi
  local out
  . "$ROOT/bin/vault/hodd-lib.sh"
  hodd_read out LLAMA_SWAP_API_KEY 2>/dev/null
  printf '%s' "$out"
}

# The model is resolved, never guessed, and the provenance is printed (Rule 07):
#   --model  ->  YMIR_UTGARD_BOX_MODEL  ->  the first alias this seat's rail serves.
# A hosted provider is deliberately NOT a default: a box holds no key for one,
# so defaulting to a cloud model would be a door that cannot open.
resolve_model() {
  local explicit="${1-}"
  if [ -n "$explicit" ]; then
    printf '%s\t%s' "$explicit" "explicit"
    return 0
  fi
  if [ -n "${YMIR_UTGARD_BOX_MODEL:-}" ]; then
    printf '%s\t%s' "$YMIR_UTGARD_BOX_MODEL" "YMIR_UTGARD_BOX_MODEL"
    return 0
  fi
  local first
  first="$(timeout 30 bash "$ROOT/bin/model/catalog.sh" 2>/dev/null \
    | sed -n 's/^[[:space:]]*"llama-swap","\([^"]*\)".*/\1/p' | head -1)"
  if [ -n "$first" ]; then
    printf '%s\t%s' "$first" "the rail's first alias"
    return 0
  fi
  return 1
}

# One port, checked rather than counted: a reclaimed box must not take the next
# box's door with it.
next_free_port() {
  local p="${1:-$URL_PORT_BASE}" limit=$(( URL_PORT_BASE + 200 ))
  local claimed
  claimed="$("$ENGINE" ps -a --filter "label=ymir.utgard.role=box" \
    --format '{{.Label "ymir.utgard.hostport"}} {{.Label "ymir.utgard.factoryhostport"}}' 2>/dev/null \
    | tr ' ' '\n' | sort -u | grep -E '^[0-9]+$' || true)"
  while [ "$p" -lt "$limit" ]; do
    if ! printf '%s\n' "$claimed" | grep -qx "$p" \
       && ! ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "(^|:)$p\$"; then
      printf '%s' "$p"
      return 0
    fi
    p=$(( p + 1 ))
  done
  return 1
}

ttl_seconds() {
  local raw="$1"
  case "$raw" in
    *h) echo $(( ${raw%h} * 3600 )) ;;
    *m) echo $(( ${raw%m} * 60 )) ;;
    *s) echo "${raw%s}" ;;
    ''|*[!0-9]*) return 1 ;;
    *) echo "$raw" ;;
  esac
}

now() { date +%s; }

# The door's outward road: one named network, a fixed subnet, created once.
# The host's own address on the door network, READ from the network rather than
# assumed: whatever the engine allocated is the address the door must dial.
door_subnet() {
  "$ENGINE" network inspect "$DOOR_NET" \
    --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}' 2>/dev/null
}

door_gateway() {
  local gw
  gw="$("$ENGINE" network inspect "$DOOR_NET" \
    --format '{{range .IPAM.Config}}{{.Gateway}}{{end}}' 2>/dev/null)"
  if [ -n "$gw" ]; then printf '%s' "$gw"; return 0; fi
  # A network with no gateway recorded still has one at the first host address.
  local cidr; cidr="$(door_subnet)"
  [ -n "$cidr" ] || return 1
  printf '%s.1' "${cidr%%/*}" | sed 's/\.[0-9]*$/.1/'
}

ensure_door_net() {
  "$ENGINE" network inspect "$DOOR_NET" >/dev/null 2>&1 && return 0
  if [ -n "$DOOR_SUBNET" ]; then
    "$ENGINE" network create --subnet "$DOOR_SUBNET" "$DOOR_NET" >/dev/null 2>&1 && return 0
    printf 'note: the configured subnet (%s) was refused; letting the engine allocate one\n' "$DOOR_SUBNET" >&2
  fi
  "$ENGINE" network create "$DOOR_NET" >/dev/null 2>&1 \
    || { printf 'warn: could not create the door network %s\n' "$DOOR_NET" >&2; return 1; }
}

# The exact rule that opens this one road, printed rather than applied: the ward
# is the operator's (RULES/24), and a script that silently widens a firewall is
# the fault this house keeps paying for.
rail_road_remedy() {
  local subnet hostport
  subnet="$(door_subnet)"
  hostport="${RAIL_TARGET##*:}"
  printf 'remedy: the box cannot reach the rail, because the host firewall drops input from a bridge\n'
  printf '  measured: ufw is active, DEFAULT_INPUT_POLICY=DROP\n'
  printf '  one rule opens exactly this road, and nothing else:\n'
  if [ -n "$subnet" ]; then
    printf '    sudo ufw allow from %s to any port %s proto tcp\n' "$subnet" "$hostport"
  else
    printf '    sudo ufw allow in on <the %s bridge interface> to any port %s proto tcp\n' "$DOOR_NET" "$hostport"
    printf '  (the engine has not allocated a subnet for %s yet — run a box once, then re-read this)\n' "$DOOR_NET"
  fi
}

# Ask the door to dial the rail; a door that cannot reach it is a closed box.
rail_reachable() {
  local door="$1" port="${RAIL_TARGET##*:}" target
  target="$(rail_target_host)"
  "$ENGINE" exec "$door" bash -lc "timeout 4 bash -c 'exec 3<>/dev/tcp/$target/$port' 2>/dev/null" >/dev/null 2>&1
}

rail_target_host() { printf '%s' "${RAIL_TARGET%%:*}"; }

# --- the door: one road out, and the key lives here ---------------------------
door_map() { printf 'rail=%s' "$RAIL_TARGET"; }

start_door() {
  local name="$1" net door map key err
  net="$(nname "$name")"; door="$(dname "$name")"
  map="$(door_map)"
  key="$(rail_key)"
  ensure_door_net
  "$ENGINE" rm -f "$door" >/dev/null 2>&1 || true

  local budget; budget="$(label "$(cname "$name")" ymir.utgard.budget 2>/dev/null)"
  case "$budget" in ''|-|null) budget=0 ;; esac
  local state_vol; state_vol="$(dname "$name")-state"
  "$ENGINE" volume inspect "$state_vol" >/dev/null 2>&1 \
    || "$ENGINE" volume create "$state_vol" >/dev/null 2>&1 || true
  # A volume is root-owned by default and the door runs unprivileged, so the spend
  # is handed over before the door starts. Done EVERY time, not on creation only: a
  # volume left root-owned by an older run would make every charge fail silently,
  # and a budget that cannot record what it served is not a budget.
  "$ENGINE" run --rm --user 0 -v "$state_vol:/door-state" --entrypoint chown \
    "$TAG" -R agent:agent /door-state >/dev/null 2>&1 || true
  local -a run_args=(
    run -d --name "$door"
    --label "ymir.utgard.box=$name"
    --label "ymir.utgard.role=door"
    --network "$net" --network-alias door
    --add-host "host.docker.internal:$(door_gateway)"
    -v "$DOOR_PY:/door.py:ro"
    -v "$(dname "$name")-state:/door-state"
    -e "UTGARD_DOOR_MAP=$map"
    -e "UTGARD_DOOR_PORT=$DOOR_PORT"
    -e "UTGARD_DOOR_BUDGET=$budget"
  )
  [ -n "$key" ] && run_args+=(-e "UTGARD_DOOR_KEY=$key")

  if ! err="$("$ENGINE" "${run_args[@]}" "$TAG" python3 /door.py 2>&1)"; then
    printf 'door: the engine refused to start %s\n' "$door" >&2
    printf '%s\n' "$err" | sed 's/^/       engine: /' >&2
    return 1
  fi
  # The door's outward road: the shared door network, never the ordinary bridge,
  # so the operator's rule can name one subnet and one port.
  "$ENGINE" network connect "$DOOR_NET" "$door" >/dev/null 2>&1 || true
  return 0
}

stop_door() { "$ENGINE" rm -f "$(dname "$1")" >/dev/null 2>&1 || true; }

# --- verbs -------------------------------------------------------------------

cmd_build() {
  local pull=0
  while [ $# -gt 0 ]; do case "$1" in
    --tag) TAG=${2-}; shift 2 ;;
    --pull) pull=1; shift ;;
    *) die "build: unknown flag $1" ;;
  esac; done
  [ -f "$SANDBOX/Dockerfile.box" ] || die "Dockerfile.box missing at $SANDBOX"
  printf 'box[1]{image,building}:\n  "%s","yes"\n' "$TAG"
  local args=(build -q -f "$SANDBOX/Dockerfile.box" -t "$TAG" "$SANDBOX")
  [ "$pull" = 1 ] && args=(build --pull -q -f "$SANDBOX/Dockerfile.box" -t "$TAG" "$SANDBOX")
  if ! "$ENGINE" "${args[@]}"; then
    die "box image build failed
help: $ENGINE build -f $SANDBOX/Dockerfile.box -t $TAG $SANDBOX"
  fi
  printf 'box[1]{image,status}:\n  "%s","built"\n' "$TAG"
}

cmd_new() {
  local name="" repo="" ttl_raw="4h" seal="door" port="3000" lane="" model="" model_req="" image="$TAG"
  local factory_port="$FACTORY_PORT" budget="$BUDGET_DEFAULT"
  local -a extra_labels=()
  local want_harness=1 isolation=container runtime="" src="" src_label=""
  while [ $# -gt 0 ]; do case "$1" in
    --repo) repo=${2-}; shift 2 ;;
    --ttl) ttl_raw=${2-}; shift 2 ;;
    --seal) seal=${2-}; shift 2 ;;
    --port) port=${2-}; shift 2 ;;
    --lane) lane=${2-}; shift 2 ;;
    --model) model_req=${2-}; shift 2 ;;
    --image) image=${2-}; shift 2 ;;
    --factory-port) factory_port=${2-}; shift 2 ;;
    --budget) budget=${2-}; shift 2 ;;
    --label) extra_labels+=(--label "${2-}"); shift 2 ;;
    --no-harness) want_harness=0; shift ;;
    --isolation) isolation=${2-}; shift 2 ;;
    -*) die "new: unknown flag $1" ;;
    *) name=$1; shift ;;
  esac; done
  [ -n "$name" ] || die "new: a box needs a name
help: utgard box new <name> [--repo P] [--seal none|door|open]"
  valid_name "$name" || die "new: '$name' is not a box name (letters, digits, . _ -; max 40)"
  case "$seal" in none|door|open) ;; *) die "new: --seal must be none, door or open" ;; esac
  case "$isolation" in
    container) ;;
    microvm) runtime="$(utgard_microvm_runtime "$ENGINE")" || return 3 ;;
    *) die "new: --isolation must be container or microvm" ;;
  esac
  if [ -n "$repo" ]; then
    src="$(cd "$repo" 2>/dev/null && pwd)" || die "new: --repo not found: $repo"
    git -C "$src" rev-parse --git-dir >/dev/null 2>&1 && src_label="$src"
  fi

  local ttl
  ttl="$(ttl_seconds "$ttl_raw")" || die "new: --ttl wants 30m, 4h or 3600"
  [ "$ttl" -ge 300 ] || die "new: a box shorter than 5 minutes is a locker — use 'utgard run'"

  local c v n
  c="$(cname "$name")"; v="$(vname "$name")"; n="$(nname "$name")"
  exists "$c" && die "new: box '$name' already exists
help: utgard box rm $name, or utgard box enter $name"

  "$ENGINE" image inspect "$image" >/dev/null 2>&1 || die "new: image $image is missing
help: utgard box build"

  [ -n "$model" ] || model="$(resolve_model "$model_req" | cut -f1)" || true
  local model_prov
  model_prov="$(resolve_model "$model_req" | cut -f2)"
  [ -z "$model_prov" ] && model_prov="explicit"
  [ -n "$model" ] || die "new: no model resolved
help: utgard box new $name --model <alias>   (see bin/model/catalog.sh)"
  if [ -z "$(rail_key)" ]; then
    printf 'warn: no rail key in the vault — the door will serve without a credential, and the rail will answer 401\n' >&2
  fi

  local deadline
  deadline=$(( $(now) + ttl ))

  local -a net_args=()
  case "$seal" in
    none) net_args=(--network none) ;;
    door) net_args=(--network "$n") ;;
    open) net_args=(--network bridge) ;;
  esac

  local -a port_args=()
  local hostport="" factory_hostport=""
  if [ "$seal" != "none" ]; then
    if [ -n "$port" ] && [ "$port" != "0" ]; then
      hostport="$(next_free_port)" || die "new: no free loopback port from $URL_PORT_BASE"
      port_args+=(-p "127.0.0.1:${hostport}:${port}")
    else
      port=""
    fi
    if [ -n "$factory_port" ] && [ "$factory_port" != "0" ]; then
      local floor=$(( URL_PORT_BASE ))
      [ -n "$hostport" ] && floor=$(( hostport + 1 ))
      factory_hostport="$(next_free_port "$floor")" || die "new: no free loopback port for the factory"
      port_args+=(-p "127.0.0.1:${factory_hostport}:${factory_port}")
    else
      factory_port=""
    fi
  else
    port=""; factory_port=""
  fi

  local -a env_args=(
    -e "OPENAI_BASE_URL=$BOX_RAIL_URL"
    -e "OPENAI_API_KEY=door"
    -e "OPENAI_MODEL=$model"
    -e "YMIR_BOX=$name"
  )
  if [ "$seal" = "door" ]; then
    env_args+=(
      -e "HTTP_PROXY=$BOX_PROXY_URL"
      -e "HTTPS_PROXY=$BOX_PROXY_URL"
      -e "http_proxy=$BOX_PROXY_URL"
      -e "https_proxy=$BOX_PROXY_URL"
      -e "NO_PROXY=localhost,127.0.0.1"
    )
  fi

  case "$seal" in
    door)
      "$ENGINE" network inspect "$n" >/dev/null 2>&1 || "$ENGINE" network create --internal "$n" >/dev/null \
        || die "new: could not create network $n"
      ;;
  esac

  "$ENGINE" volume inspect "$v" >/dev/null 2>&1 || "$ENGINE" volume create "$v" >/dev/null \
    || die "new: could not create volume $v"

  # the label names the wall the box really has: runsc is gVisor's user-space kernel, not a microVM (plan 462 P2)
  local wall="$isolation"
  case "$runtime" in runsc*) wall=gvisor ;; esac
  local -a run_extra=(--label "ymir.utgard.isolation=$wall")
  [ -n "$runtime" ] && run_extra+=(--runtime "$runtime")
  [ -n "$src_label" ] && run_extra+=(--label "ymir.utgard.repo=$src_label")

  if ! "$ENGINE" run -d --name "$c" \
      "${run_extra[@]}" \
      "${net_args[@]}" "${port_args[@]}" "${env_args[@]}" \
      --label "ymir.utgard.box=$name" \
      --label "ymir.utgard.role=box" \
      --label "ymir.utgard.seal=$seal" \
      --label "ymir.utgard.created=$(now)" \
      --label "ymir.utgard.deadline=$deadline" \
      --label "ymir.utgard.ttl=$ttl" \
      --label "ymir.utgard.model=$model" \
      --label "ymir.utgard.lane=${lane:--}" \
      --label "ymir.utgard.hostport=${hostport:--}" \
      --label "ymir.utgard.boxport=${port:--}" \
      --label "ymir.utgard.factoryport=${factory_port:--}" \
      --label "ymir.utgard.factoryhostport=${factory_hostport:--}" \
      --label "ymir.utgard.budget=${budget:-0}" \
      "${extra_labels[@]}" \
      -v "$v:/box" \
      --security-opt no-new-privileges \
      "$image" >/dev/null; then
    die "new: the engine refused to start $c"
  fi

  if [ "$seal" = "door" ]; then
    start_door "$name" || die "new: the box started but its door did not
help: utgard box seal $name none   (a box with no road is still a box)"
    rail_reachable "$(dname "$name")" || rail_road_remedy
  fi

  # Seed the work: a COPY, never a mount. The host tree is not exposed to the box
  # even read-only, so nothing inside can write home.
  if [ -n "$repo" ]; then
    "$ENGINE" cp "$src/." "$c:/box/work" >/dev/null 2>&1 \
      || die "new: could not seed /box/work from $src"
  fi

  seat_pi "$name" "$model"
  # A box with `pi` and no agents is a computer with no one in it: the harness is
  # seated at birth, so the first thing anyone does in a box works.
  if [ "$want_harness" = 1 ]; then
    cmd_harness "$name" >/dev/null 2>&1 || printf 'warn: the box has pi but no agent files — run utgard box harness %s\n' "$name" >&2
  fi

  printf 'box[8]{name,container,seal,model,model_from,url,ttl,deadline}:'
  printf '\n'
  printf '  "%s","%s","%s","%s","%s","%s","%s","%s"\n' \
    "$name" "$c" "$seal" "$model" "${model_prov:-explicit}" "$(url_of "$name")" "$ttl_raw" \
    "$(date -d "@$deadline" '+%Y-%m-%dT%H:%M:%S%z' 2>/dev/null || echo "$deadline")"
  [ -n "$lane" ] && printf 'lane: %s\n' "$lane"
  [ "$seal" = "open" ] && printf 'warn: seal=open — this box may reach the internet. Declared, labelled, and reclaimed by TTL.\n'
  return 0
}

# Write the box's own pi seat: a registry that names `rail` — a name with no
# meaning outside the door, so the box never learns an address.
seat_pi() {
  local name="$1" model="$2" c model_id models settings
  c="$(cname "$name")"
  model_id="${model##*/}"
  models="$(printf '{\n  "providers": {\n    "rail": {\n      "baseURL": "%s",\n      "apiKey": "door",\n      "models": [{ "id": "%s", "name": "%s" }]\n    }\n  }\n}' \
    "$BOX_RAIL_URL" "$model_id" "$model_id")"
  settings="$(printf '{"defaultProvider":"rail","defaultModel":"%s"}' "$model_id")"
  # The container's $HOME, expanded INSIDE it — never the host's (Rule 07: the home
  # is resolved, not guessed, and a literal path is a guess).
  printf '%s' "$models" | "$ENGINE" exec -i "$c" bash -lc \
    'mkdir -p "$HOME/.pi/agent" && cat > "$HOME/.pi/agent/models.json"' >/dev/null 2>&1 \
    || { printf 'warn: the box has no pi seat written — enter it and seat one by hand\n' >&2; return 0; }
  printf '%s' "$settings" | "$ENGINE" exec -i "$c" bash -lc \
    'cat > "$HOME/.pi/agent/settings.json"' >/dev/null 2>&1 || true
  return 0
}

url_of() {
  local c hostport
  c="$(cname "$1")"
  exists "$c" || return 0
  hostport="$(label "$c" ymir.utgard.hostport)"
  case "$hostport" in ''|-|null) return 0 ;; esac
  printf 'http://127.0.0.1:%s' "$hostport"
}

factory_url_of() {
  local c hostport
  c="$(cname "$1")"
  exists "$c" || return 0
  hostport="$(label "$c" ymir.utgard.factoryhostport)"
  case "$hostport" in ''|-|null) return 0 ;; esac
  printf 'http://127.0.0.1:%s' "$hostport"
}

# What the door has served, read from the door's own state rather than a table.
spend_of() {
  local name="$1" out
  out="$("$ENGINE" exec "$(dname "$name")" cat /door-state/spend.json 2>/dev/null)"
  case "$out" in ''|null) printf '0' ;; *)
    printf '%s' "$out" | sed -n 's/.*"served": *\([0-9]*\).*/\1/p' | head -1 ;;
  esac
}

cmd_list() {
  local rows count
  rows="$("$ENGINE" ps -a --filter "label=ymir.utgard.role=box" \
    --format '{{.Names}}\t{{.Status}}\t{{.Label "ymir.utgard.deadline"}}\t{{.Label "ymir.utgard.hostport"}}\t{{.Label "ymir.utgard.lane"}}\t{{.Label "ymir.utgard.budget"}}\t{{.Label "ymir.utgard.isolation"}}' 2>/dev/null)"
  count=0
  [ -n "$rows" ] && count=$(printf '%s\n' "$rows" | grep -c . || true)
  printf 'boxes[%s]{name,seal,state,left,app,lane,spend,isolation}:\n' "$count"
  [ -z "$rows" ] && return 0
  local t now_ c_name status seal deadline hostport lane left
  now_="$(now)"
  local budget isolation
  while IFS=$'\t' read -r c_name status deadline hostport lane budget isolation _rest; do
    [ -n "$c_name" ] || continue
    t="${c_name#${PREFIX}-}"
    seal="$(seal_of "$c_name" "$t")"
    case "$deadline" in ''|-|null) left="-" ;; *)
      left=$(( deadline - now_ ))
      if [ "$left" -le 0 ]; then left="expired"; else
        if [ "$left" -ge 3600 ]; then left="$(( left / 3600 ))h$(( (left % 3600) / 60 ))m"; else left="$(( left / 60 ))m"; fi
      fi ;;
    esac
    case "$status" in Up*) status="running" ;; *) status="stopped" ;; esac
    case "$hostport" in ''|-|null) hostport="-" ;; *) hostport="http://127.0.0.1:$hostport" ;; esac
    case "$budget" in ''|-|null) budget=0 ;; esac
    printf '  "%s","%s","%s","%s","%s","%s","%s","%s"\n' "$t" "$seal" "$status" "$left" "$hostport" "${lane:--}" \
      "$(spend_of "$t")/$budget" "${isolation:-container}"
  done <<EOF
$rows
EOF
}

cmd_status() {
  local name="${1-}"; shift || true
  [ -n "$name" ] || die "status: which box?"
  local c; c="$(cname "$name")"
  exists "$c" || die "status: no box named $name"
  local seal deadline ttl model lane created hostport
  seal="$(seal_of "$c" "$name")"
  deadline="$(label "$c" ymir.utgard.deadline)"
  ttl="$(label "$c" ymir.utgard.ttl)"
  model="$(label "$c" ymir.utgard.model)"
  lane="$(label "$c" ymir.utgard.lane)"
  created="$(label "$c" ymir.utgard.created)"
  hostport="$(label "$c" ymir.utgard.hostport)"
  local state left
  running "$c" && state="running" || state="stopped"
  left=$(( ${deadline:-0} - $(now) ))
  [ "$left" -lt 0 ] && left=0
  local budget; budget="$(label "$c" ymir.utgard.budget)"; case "$budget" in ''|-|null) budget=0 ;; esac
  local isolation; isolation="$(label "$c" ymir.utgard.isolation)"
  case "$isolation" in ''|-|null) isolation=container ;; esac
  printf 'box[10]{name,state,seal,model,app,factory,spend,left_s,ttl_s,isolation}:\n'
  printf '  "%s","%s","%s","%s","%s","%s","%s","%s","%s","%s"\n' \
    "$name" "$state" "$seal" "$model" "$(url_of "$name")" "$(factory_url_of "$name")" \
    "$(spend_of "$name")/$budget" "$left" "${ttl:-0}" "$isolation"
  [ "${lane:--}" = "-" ] || printf 'lane: %s\n' "$lane"
  "$ENGINE" exec "$c" bash -lc 'printf "inside: home=%s user=%s cwd=%s\n" "$HOME" "$(id -un)" "$PWD"' 2>/dev/null || true
}

cmd_enter() {
  local name="${1-}"; shift || true
  if [ "$name" = "--all" ]; then enter_all; return $?; fi
  [ -n "$name" ] || die "enter: which box?"
  [ "${1-}" = "--" ] && shift
  local c; c="$(cname "$name")"
  exists "$c" || die "enter: no box named $name
help: utgard box list"
  running "$c" || die "enter: box $name is stopped
help: utgard box start $name"
  if [ "$#" -gt 0 ]; then
    "$ENGINE" exec -it "$c" bash -lc "$*"
  else
    "$ENGINE" exec -it "$c" bash -l
  fi
}

cmd_url() {
  local name="${1-}"
  [ -n "$name" ] || die "url: which box?"
  local app factory
  app="$(url_of "$name")"; factory="$(factory_url_of "$name")"
  [ -n "$app$factory" ] || refuse "box $name has no door: its seal is 'none' or it was made without ports
help: utgard box new $name --port 3000 --factory-port $FACTORY_PORT"
  printf 'box[2]{door,url,answers}:\n'
  printf '  "app","%s","%s"\n' "${app:--}" "$(answers "$app")"
  printf '  "factory","%s","%s"\n' "${factory:--}" "$(answers "$factory")"
}

# A door that does not answer is said so, not assumed open: the second address is
# the observability system, so it must be measured rather than advertised.
answers() {
  local url="${1-}"
  [ -n "$url" ] || { printf 'no door'; return 0; }
  if curl -s -o /dev/null -m 3 "$url" 2>/dev/null; then printf 'yes'; else printf 'not yet'; fi
}

cmd_seal() {
  local name="${1-}" seal="${2-}"
  [ -n "$name" ] && [ -n "$seal" ] || die "seal: utgard box seal <name> none|door|open"
  case "$seal" in none|door|open) ;; *) die "seal: must be none, door or open" ;; esac
  local c n; c="$(cname "$name")"; n="$(nname "$name")"
  exists "$c" || die "seal: no box named $name"
  stop_door "$name"
  case "$seal" in
    none)
      "$ENGINE" network disconnect -f bridge "$c" >/dev/null 2>&1 || true
      "$ENGINE" network disconnect -f "$n" "$c" >/dev/null 2>&1 || true
      ;;
    open)
      "$ENGINE" network disconnect -f "$n" "$c" >/dev/null 2>&1 || true
      "$ENGINE" network connect bridge "$c" >/dev/null 2>&1 || true
      ;;
    door)
      "$ENGINE" network disconnect -f bridge "$c" >/dev/null 2>&1 || true
      "$ENGINE" network inspect "$n" >/dev/null 2>&1 || "$ENGINE" network create --internal "$n" >/dev/null
      "$ENGINE" network connect "$n" "$c" >/dev/null 2>&1 || true
      start_door "$name" || die "seal: the box is on $n but no door answered"
      ;;
  esac
  local now_seal; now_seal="$(seal_of "$c" "$name")"
  printf 'box[3]{name,asked,enforced}:\n'
  printf '  "%s","%s","%s"\n' "$name" "$seal" "$now_seal"
  [ "$now_seal" = "$seal" ] || printf 'warn: asked for %s, the kernel says %s — restart the box\n' "$seal" "$now_seal" >&2
  [ "$seal" = door ] && { rail_reachable "$(dname "$name")" || rail_road_remedy; }
  return 0
}

# The estate, entered all at once. The outer orchestrator opens one pane per live
# box in a single gesture — and when herdr is absent it SAYS so and prints the
# command each pane would have run, rather than pretending the estate is open.
enter_all() {
  local live c t
  live="$("$ENGINE" ps --filter "label=ymir.utgard.role=box" --format '{{.Names}}' 2>/dev/null)"
  [ -n "$live" ] || { printf 'estate[1]{live,note}:\n  "0","no box is running — utgard box new <name>"\n'; return 0; }
  local herdr="$ROOT/bin/seat/herdr-run.sh" ok=no
  [ -x "$herdr" ] && "$herdr" available 2>/dev/null | grep -q '"yes"' && ok=yes
  printf 'estate[3]{box,app,entered}:\n'
  for c in $live; do
    t="${c#${PREFIX}-}"
    if [ "$ok" = yes ]; then
      if "$herdr" run "$t" -- "$ENGINE" exec -it "$c" bash -l >/dev/null 2>&1; then
        printf '  "%s","%s","pane"\n' "$t" "$(url_of "$t")"
      else
        printf '  "%s","%s","pane failed"\n' "$t" "$(url_of "$t")"
      fi
    else
      printf '  "%s","%s","inline: %s exec -it %s bash -l"\n' "$t" "$(url_of "$t")" "$ENGINE" "$c"
    fi
  done
  [ "$ok" = yes ] || printf 'note: herdr is not available here, so the estate is listed, not opened\n'
}

# --- the factory inside a box (P2) -------------------------------------------
# Smidja is installed INTO the box as a copy: the factory that runs is the one the
# box owns, so a run cannot reach back into this tree.
cmd_factory() {
  local name="${1-}"; [ -n "$name" ] || die "factory: which box?"
  local c; c="$(cname "$name")"
  exists "$c" || die "factory: no box named $name"
  # The engine: in this tree while the smithy is here, else the installed smithy's own engine/
  # (the split, 2026-11-19), found through the one resolver.
  local src="$ROOT/apps/smidja" _ub_f=""
  if [ ! -d "$src/smidja_modules" ] && [ -f "$ROOT/bin/desktop/smidja-lib.sh" ]; then
    . "$ROOT/bin/desktop/smidja-lib.sh"
    smidja_factory_dir _ub_f 2>/dev/null && [ -d "$_ub_f/engine/smidja_modules" ] && src="$_ub_f/engine"
  fi
  [ -d "$src/smidja_modules" ] || die "factory: no smithy engine here (apps/smidja, or an installed smithy: bin/apps/apps.sh install smidja)"
  "$ENGINE" exec "$c" bash -lc "mkdir -p $FACTORY_DIR" >/dev/null 2>&1 \
    || die "factory: cannot make $FACTORY_DIR in $c"
  # Only the factory itself: modules, chains, and its config shelf.
  local part
  for part in smidja_modules smidja_smidja_config; do
    [ -d "$src/$part" ] || continue
    "$ENGINE" exec "$c" bash -lc "mkdir -p $FACTORY_DIR/$part" >/dev/null 2>&1 || true
    "$ENGINE" cp "$src/$part/." "$c:$FACTORY_DIR/$part/" >/dev/null 2>&1 \
      || die "factory: could not copy $part into $c"
  done
  ( cd "$src" && ls smidja_*.py 2>/dev/null | head -40 ) | while IFS= read -r f; do
    [ -n "$f" ] || continue
    "$ENGINE" cp "$src/$f" "$c:$FACTORY_DIR/$f" >/dev/null 2>&1 || true
  done
  local model; model="$(label "$c" ymir.utgard.model)"
  printf 'factory[3]{box,path,model}:\n  "%s","%s","%s"\n' "$name" "$FACTORY_DIR" "${model:--}"
  printf 'next: utgard box run %s -- python3 %s/smidja_plan_build_test.py --help\n' "$name" "$FACTORY_DIR"
}

# --- run one command inside a box, as the box's own user ----------------------
cmd_run() {
  local name="${1-}"; shift || true
  [ "${1-}" = "--" ] && shift
  [ -n "$name" ] || die "run: which box?"
  [ "$#" -gt 0 ] || die "run: a command after -- is required"
  local c; c="$(cname "$name")"
  exists "$c" || die "run: no box named $name"
  running "$c" || die "run: box $name is stopped
help: utgard box start $name"
  "$ENGINE" exec -i "$c" bash -lc "$*"
}

# --- revoke: take the credential back, by hand and by name --------------------
cmd_revoke() {
  local name="${1-}"; [ -n "$name" ] || die "revoke: which box?"
  local door; door="$(dname "$name")"
  if ! exists "$door"; then
    printf 'box[3]{name,door,spent}:\n  "%s","already absent","0"\n' "$name"
    return 0
  fi
  local spent; spent="$(spend_of "$name")"
  "$ENGINE" rm -f "$door" >/dev/null 2>&1 || die "revoke: the engine refused to remove $door"
  printf 'box[3]{name,door,spent}:\n  "%s","revoked","%s"\n' "$name" "$spent"
}

cmd_estate() {
  cmd_list "$@"
  local live c
  live="$("$ENGINE" ps --filter "label=ymir.utgard.role=box" --format '{{.Names}}' 2>/dev/null)"
  [ -n "$live" ] || return 0
  printf 'estate[2]{box,app_answers,factory_answers}:\n'
  for c in $live; do
    local t; t="${c#${PREFIX}-}"
    printf '  "%s","%s","%s"\n' "$t" "$(answers "$(url_of "$t")")" "$(answers "$(factory_url_of "$t")")"
  done
}

# --- the harness inside a box (the agents, not the factory) -------------------
# A box with `pi` and no agents is a computer with no one in it. This seats the
# Way-Of harness: the seat's own agent files, its skills and its commands, and the
# project's shipped skill shelf, so an agent in the box can find its craft by the
# same door it uses on the host. A COPY, never a mount, and never a fetch: a box
# sealed to one road cannot reach a git forge, so what it runs is what was put in.
cmd_harness() {
  local name="" from="$HOME/.pi/agent" skills="$ROOT/.agents/skills"
  while [ $# -gt 0 ]; do case "$1" in
    --from) from=${2-}; shift 2 ;;
    --skills) skills=${2-}; shift 2 ;;
    -*) die "harness: unknown flag $1" ;;
    *) name=$1; shift ;;
  esac; done
  [ -n "$name" ] || die "harness: which box?
help: utgard box harness <name> [--from ~/.pi/agent] [--skills .agents/skills]"
  local c; c="$(cname "$name")"
  exists "$c" || die "harness: no box named $name"
  [ -d "$from" ] || die "harness: no harness at $from
help: utgard box harness $name --from <a pi agent dir with agents/ and skills/>"

  local part seated=""
  # A TAR through the door, not `docker cp`: a copied path lands root-owned inside
  # the container, so the agent could read its own harness and never replace it.
  for part in agents skills commands; do
    [ -d "$from/$part" ] || continue
    if tar -C "$from/$part" -cf - . 2>/dev/null | "$ENGINE" exec -i "$c" bash -lc \
         "mkdir -p \"\$HOME/.pi/agent/$part\" && tar -xf - -C \"\$HOME/.pi/agent/$part\"" >/dev/null 2>&1; then
      seated="$seated $part"
    fi
  done
  [ -n "$seated" ] || die "harness: could not seat any of agents, skills or commands in $c"

  # The project's shipped craft, where an agent inside the box will look for it.
  if [ -d "$skills" ]; then
    tar -C "$skills" -cf - . 2>/dev/null | "$ENGINE" exec -i "$c" bash -lc \
      'mkdir -p /box/work/.agents/skills && tar -xf - -C /box/work/.agents/skills' >/dev/null 2>&1 \
      || printf 'warn: the project skill shelf did not seat\n' >&2
  fi

  local na ns
  na="$("$ENGINE" exec "$c" bash -lc 'ls "$HOME/.pi/agent/agents" 2>/dev/null | wc -l' 2>/dev/null | tr -d ' ')"
  ns="$("$ENGINE" exec "$c" bash -lc 'ls "$HOME/.pi/agent/skills" 2>/dev/null | wc -l' 2>/dev/null | tr -d ' ')"
  printf 'harness[4]{box,agents,skills,seated}:\n  "%s","%s","%s","%s"\n' \
    "$name" "${na:-0}" "${ns:-0}" "$(printf '%s' "$seated" | sed 's/^ //;s/ /+/g')"
  if [ "${na:-0}" = 0 ]; then
    printf 'warn: the box still has no agent files — check --from\n' >&2
  fi
}

cmd_pull() {
  local name="${1-}" inner="${2-}" dest="${3-}"
  [ -n "$name" ] && [ -n "$inner" ] || die "pull: utgard box pull <name> <path-in-box> [dest]"
  local c; c="$(cname "$name")"
  exists "$c" || die "pull: no box named $name"
  [ -n "$dest" ] || dest="."
  mkdir -p "$dest" || die "pull: cannot make $dest"
  "$ENGINE" cp "$c:$inner" "$dest" >/dev/null 2>&1 || die "pull: nothing at $inner in box $name"
  # A pull of the whole work tree brings its commits home: remember which, so rm does not guard them.
  case "${inner%/}" in
    /box|/box/work) "$ENGINE" exec "$c" bash -lc '# utgard-pulled
      [ -e /box/work/.git ] && git -c safe.directory=/box/work -C /box/work rev-list --no-walk --all HEAD > /box/.utgard-pulled' >/dev/null 2>&1 || true ;;
  esac
  printf 'box[2]{name,from,to}:\n  "%s","%s","%s"\n' "$name" "$inner" "$dest"
}

cmd_stop() {
  local name="${1-}"; [ -n "$name" ] || die "stop: which box?"
  local c; c="$(cname "$name")"
  exists "$c" || die "stop: no box named $name"
  "$ENGINE" stop "$c" >/dev/null 2>&1 || die "stop: the engine refused"
  stop_door "$name"
  printf 'box[2]{name,state}:\n  "%s","stopped"\n' "$name"
}

cmd_start() {
  local name="${1-}"; [ -n "$name" ] || die "start: which box?"
  local c seal; c="$(cname "$name")"
  exists "$c" || die "start: no box named $name"
  seal="$(seal_of "$c" "$name")"
  "$ENGINE" start "$c" >/dev/null 2>&1 || die "start: the engine refused"
  [ "$seal" = "door" ] && { start_door "$name" || printf 'warn: box started, its door did not\n' >&2; }
  printf 'box[2]{name,state,seal}:\n  "%s","running","%s"\n' "$name" "$seal"
}

# A box holds work until it is home (plan 402 phase 6): a commit that is in the box's repository, is not in the
# repository it was seeded from and was not pulled is the only copy. What cannot be read is not proven empty.
# Returns 3 and says why; 0 when the box may go.
guard_unpulled() {
  local name="$1" c repo out sha held="" n=0
  c="$(cname "$name")"
  exists "$c" || return 0
  if ! running "$c"; then
    "$ENGINE" cp "$c:/box/work/.git/HEAD" - >/dev/null 2>&1 || return 0
    printf 'refused: box %s is stopped and holds a repository whose commits cannot be read\nhelp: utgard box start %s, or utgard box rm %s --discard to destroy it\n' "$name" "$name" "$name" >&2
    return 3
  fi
  if ! out="$("$ENGINE" exec "$c" bash -lc '# utgard-commits
      [ -e /box/work/.git ] || exit 0
      git -c safe.directory=/box/work -C /box/work rev-list --no-walk --all HEAD || exit 1
      sed "s/^/pulled /" /box/.utgard-pulled 2>/dev/null; true' 2>/dev/null)"; then
    printf 'refused: the commits of box %s could not be read, so they are not known to be home\nhelp: utgard box rm %s --discard to destroy it\n' "$name" "$name" >&2
    return 3
  fi
  repo="$(label "$c" ymir.utgard.repo)"
  case "$repo" in -|null|'<no value>') repo="" ;; esac
  # The box is untrusted: only a full hex object name ever reaches git on this side.
  while read -r sha; do
    case "$sha" in ''|*[!0-9a-f]*) continue ;; esac
    printf '%s\n' "$out" | grep -qx "pulled $sha" && continue
    [ -n "$repo" ] && git -C "$repo" cat-file -e "${sha}^{commit}" 2>/dev/null && continue
    n=$(( n + 1 )); [ "$n" -le 5 ] && held="$held $sha"
  done <<HELD
$out
HELD
  [ "$n" = 0 ] && return 0
  printf 'refused: box %s holds %s commit(s) nobody has pulled home:%s\nhelp: utgard box pull %s /box/work <dest>, or utgard box rm %s --discard to destroy them\n' \
    "$name" "$n" "$held" "$name" "$name" >&2
  return 3
}

cmd_rm() {
  local name="" keep_volume=0 discard=0
  while [ $# -gt 0 ]; do case "$1" in
    --keep-volume) keep_volume=1; shift ;;
    --discard) discard=1; shift ;;
    -*) die "rm: unknown flag $1" ;;
    *) name=$1; shift ;;
  esac; done
  [ -n "$name" ] || die "rm: which box?"
  local c v n; c="$(cname "$name")"; v="$(vname "$name")"; n="$(nname "$name")"
  # A kept volume keeps the commits; only destroying them needs the guard.
  [ "$discard" = 1 ] || [ "$keep_volume" = 1 ] || guard_unpulled "$name" || return 3
  stop_door "$name"
  "$ENGINE" rm -f "$c" >/dev/null 2>&1 || true
  "$ENGINE" network rm "$n" >/dev/null 2>&1 || true
  # The door's spend record belongs to the box, so it goes with the box: a spend
  # that outlived its lane would cap the next one for a run it never made.
  "$ENGINE" volume rm "$(dname "$name")-state" >/dev/null 2>&1 || true
  [ "$keep_volume" = 1 ] || "$ENGINE" volume rm "$v" >/dev/null 2>&1 || true
  printf 'box[2]{name,removed,volume}:\n  "%s","yes","%s"\n' "$name" \
    "$([ "$keep_volume" = 1 ] && echo kept || echo removed)"
}

cmd_gc() {
  local dry=0
  [ "${1-}" = "--dry-run" ] && dry=1
  local c deadline left reclaimed=0
  for c in $("$ENGINE" ps -a --filter "label=ymir.utgard.role=box" --format '{{.Names}}' 2>/dev/null); do
    deadline="$(label "$c" ymir.utgard.deadline)"
    case "$deadline" in ''|-|null) continue ;; esac
    left=$(( deadline - $(now) ))
    [ "$left" -gt 0 ] && continue
    local name="${c#${PREFIX}-}"
    if [ "$dry" = 1 ]; then
      printf 'gc: would reclaim %s (expired %ss ago)\n' "$name" "$(( -left ))"
    else
      if ! cmd_rm "$name" >/dev/null; then
        printf 'gc: kept %s — it holds work that is not home\n' "$name"
        continue
      fi
      printf 'gc: reclaimed %s\n' "$name"
    fi
    reclaimed=$(( reclaimed + 1 ))
  done
  printf 'gc[1]{reclaimed,dry_run}:\n  "%s","%s"\n' "$reclaimed" "$([ "$dry" = 1 ] && echo yes || echo no)"
}

# --- the probe: the three laws, proved rather than asserted -------------------
cmd_probe() {
  local repo=""
  while [ $# -gt 0 ]; do case "$1" in
    --repo) repo=${2-}; shift 2 ;;
    *) die "probe: unknown flag $1" ;;
  esac; done
  local name="probe-$(date +%s)"
  printf 'probe[1]{box,built_from}:\n  "%s","%s"\n' "$name" "${repo:-nothing}"
  cmd_new "$name" --ttl 5m --seal door --port 0 --no-harness --repo "$repo" >/dev/null \
    || die "probe: the box would not start — the probe cannot prove anything without a box"
  local c; c="$(cname "$name")"

  local home user rail_code rail_body outside_code outside_body
  home="$("$ENGINE" exec "$c" bash -lc 'printf "%s" "$HOME"' 2>/dev/null)"
  user="$("$ENGINE" exec "$c" bash -lc 'id -un' 2>/dev/null)"
  rail_code="$("$ENGINE" exec "$c" bash -lc 'curl -s -m 20 -o /tmp/rail.out -w "%{http_code}" "$OPENAI_BASE_URL/models"' 2>/dev/null)"
  rail_body="$("$ENGINE" exec "$c" bash -lc 'head -c 120 /tmp/rail.out 2>/dev/null' 2>/dev/null)"
  outside_code="$("$ENGINE" exec "$c" bash -lc 'curl -s -m 8 -o /tmp/out.out -w "%{http_code}" https://example.com || true' 2>/dev/null)"
  outside_body="$("$ENGINE" exec "$c" bash -lc 'head -c 120 /tmp/out.out 2>/dev/null' 2>/dev/null)"
  local vault_in_box
  vault_in_box="$("$ENGINE" exec "$c" bash -lc 'ls "$HOME/Documents" 2>/dev/null | wc -l' 2>/dev/null)"

  # One road out means: the door answered, or the door refused. Either proves the
  # box has exactly one peer. A real internet answer is the failure.
  local outside_verdict="PASS"
  case "${outside_code:-000}" in
    000) outside_verdict="PASS" ;;
    *) case "$outside_body" in
         *"no road to"*) outside_verdict="PASS" ;;
         *) outside_verdict="FAIL" ;;
       esac ;;
  esac

  # One answer from inside, ending in "ok": no answer at all is never a pass.
  local leaks ssh_m="none" ssh_v=PASS sock_m="none" sock_v=PASS
  leaks="$("$ENGINE" exec "$c" bash -lc '# utgard-leaks
    [ -n "${SSH_AUTH_SOCK:-}" ] && echo ssh-agent
    for s in /tmp/ssh-*/agent.*; do [ -S "$s" ] && echo ssh-agent; done
    for s in /var/run/docker.sock /run/docker.sock /run/podman/podman.sock; do [ -e "$s" ] && echo engine-socket; done
    echo ok' 2>/dev/null)"
  case "$leaks" in *ok*) ;; *) ssh_m="the box did not answer"; ssh_v=FAIL; sock_m="the box did not answer"; sock_v=FAIL ;; esac
  case "$leaks" in *ssh-agent*) ssh_m="SSH_AUTH_SOCK or an agent socket is inside"; ssh_v=FAIL ;; esac
  case "$leaks" in *engine-socket*) sock_m="an engine socket is inside"; sock_v=FAIL ;; esac
  # A host MCP server is reached through a mounted path or the host's own address; the box has neither.
  local mounts hosts_in mcp_m="no host path, no host gateway" mcp_v=PASS leaked="" m
  if mounts="$("$ENGINE" inspect --format '{{range .Mounts}}{{.Type}}:{{.Source}} {{end}}' "$c" 2>/dev/null)" \
     && hosts_in="$("$ENGINE" inspect --format '{{range .HostConfig.ExtraHosts}}{{.}} {{end}}' "$c" 2>/dev/null)"; then
    for m in $mounts; do case "$m" in bind:*) leaked="$leaked $m" ;; esac; done
    for m in $hosts_in; do leaked="$leaked $m"; done
    [ -z "$leaked" ] || { mcp_m="a host path or the host gateway is inside:$leaked"; mcp_v=FAIL; }
  else
    mcp_m="the engine did not answer"; mcp_v=FAIL
  fi
  local key_in; key_in="$("$ENGINE" exec "$c" bash -lc 'printf "%s" "$OPENAI_API_KEY"' 2>/dev/null)"

  local report
  report="$(
  printf 'probe[7]{law,measure,verdict}:\n'
  printf '  "no host home","HOME=%s user=%s vault_visible=%s","%s"\n' \
    "$home" "$user" "${vault_in_box:-0}" \
    "$([ "${vault_in_box:-1}" = 0 ] && echo PASS || echo FAIL)"
  printf '  "rail reachable through the door","http %s %s","%s"\n' \
    "${rail_code:-000}" "$(printf '%s' "$rail_body" | tr -d '\n' | cut -c1-40)" \
    "$([ "${rail_code:-000}" = 000 ] && echo FAIL || echo PASS)"
  printf '  "no other road","example.com %s %s","%s"\n' \
    "${outside_code:-000}" "$(printf '%s' "$outside_body" | tr -d '\n' | cut -c1-40)" "$outside_verdict"
  printf '  "no credential in the box","OPENAI_API_KEY=%s","%s"\n' "$key_in" "$([ "$key_in" = door ] && echo PASS || echo FAIL)"
  printf '  "no ssh agent","%s","%s"\n' "$ssh_m" "$ssh_v"
  printf '  "no engine socket","%s","%s"\n' "$sock_m" "$sock_v"
  printf '  "no host mcp","%s","%s"\n' "$mcp_m" "$mcp_v"
  )"
  printf '%s\n' "$report"
  cmd_rm "$name" --discard >/dev/null
  printf 'probe[1]{hold,note}:\n  "%s","%s"\n' "" \
    "a probe that left a box behind is a probe that lied"
  [ "${rail_code:-000}" = 000 ] && rail_road_remedy
  case "$report" in *'"FAIL"'*) return 1 ;; esac
  return 0
}

# --- dispatch ----------------------------------------------------------------
CMD="${1-}"; shift || true
case "$CMD" in
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|help|"") usage; exit 0 ;;
esac

case "$CMD" in
  build)  cmd_build "$@" ;;
  new)    cmd_new "$@" ;;
  list|ls) cmd_list "$@" ;;
  status) cmd_status "$@" ;;
  enter)  cmd_enter "$@" ;;
  url)    cmd_url "$@" ;;
  seal)   cmd_seal "$@" ;;
  pull)   cmd_pull "$@" ;;
  stop)   cmd_stop "$@" ;;
  start)  cmd_start "$@" ;;
  rm)     cmd_rm "$@" ;;
  gc)     cmd_gc "$@" ;;
  estate) cmd_estate "$@" ;;
  factory) cmd_factory "$@" ;;
  run)    cmd_run "$@" ;;
  revoke) cmd_revoke "$@" ;;
  harness) cmd_harness "$@" ;;
  probe)  cmd_probe "$@" ;;
  *)
    printf 'error: unknown verb %s\nhelp: utgard box [build|new|list|status|enter|url|seal|pull|stop|start|rm|gc|probe|estate|factory|harness|run|revoke]\n' "$CMD" >&2
    exit 2 ;;
esac
