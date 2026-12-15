#!/usr/bin/env bash
# catalog.sh — THE door to what this machine can serve.
#
# WHY THIS EXISTS (audit 2026-10-24, hodd/docs/audits/2026-10-24-the-model-knowledge-audited.md): pi already
# knows every model on the machine — `pi --list-models` answered 496 models across 5 providers, including the
# 30 opencode-go models — but nothing told an agent so at boot, and three other places kept their own opinion
# (model-resolve's table, the spawn guard's heuristic, and a prose provider table in AGENTS.md naming LM Studio
# on :1234, a door the Allfather retired). A session therefore rediscovered the catalogue by probing, and the
# answers disagreed. This door is the one answer.
#
#   catalog.sh              every model, TOON (provider · model · context · max-out)
#   catalog.sh --providers  the providers and how many models each serves
#   catalog.sh --price <provider/model|model>   dollars per million tokens, from pi's own catalogue files
#   catalog.sh --has <provider/model>   exit 0 when the pair is listed, 1 when it is not (nearest named)
#   catalog.sh --require <model> [--harness h]  refuse a model this door cannot serve, nearest named
#   catalog.sh --lane-state <lane>      one lane's state (up · capped · absent · signed-in-as)
#   catalog.sh --lanes                  every recorded lane state, TOON
#   catalog.sh --lane-open <lane>       exit 0 when the lane can take a run, 1 when capped/absent
#   catalog.sh --lane-set <lane> <state> [--until <time>] [--detail <text>]  record a lane state
#   catalog.sh --lane-refusal <lane> [--text <text>|--text -] [--until <time>]  record a cap from a refusal
#   catalog.sh --nearest <provider/model>  the closest listed model name
#   catalog.sh --which-pi   which harness binary answered, and by which channel
#   catalog.sh --check      exit 0 when the catalogue can be read at all; 1 (loudly) when it cannot
#
# The harness rule follows from the catalogue rather than from prose: a model pi lists is pi's to serve.
#
# THE BINARY IS PROBED, NEVER ASSUMED (2026-11-09, plan 229). A bare `pi` is a promise
# that the caller's PATH is an interactive one — and the gate is not: its unit sets
# PATH=$HOME/.bun/bin:/usr/bin:/bin, where a npm-global or a mise-shimmed pi is
# invisible. The dial then read the window as zero and painted "—" (measured on this
# seat and on the heart). So the binary is resolved here, once, by channel: PI_BIN,
# then PATH, then the documented install channels below. It is REPORTED, never
# installed, and the operator's PATH, rc and npm config are never edited — the same
# boundary bin/pi/pi-ensure.sh drew on 2026-09-30.

# card:
#   id: model-catalog
#   does: list every model this machine can serve
#   when: which models are available; can this machine serve a model
#   run: bin/model/catalog.sh
#   effect: read
#   test: bin/seat/tests/test_doors_fleet_path.sh
# end card
set -euo pipefail

usage() { sed -n '2,36p' "$0" | sed 's/^# \{0,1\}//'; }

# The documented channels, in one place. A seat that keeps pi somewhere else names it
# with PI_BIN — one documented override, never a second table (Rule 07). macOS,
# Homebrew, mise, npm-global, a hand-installed binary: all reachable, none assumed.
pi_channels() {
  printf '%s\n' \
    "$HOME/.npm-global/bin/pi" \
    "$HOME/.local/share/mise/shims/pi" \
    "$HOME/.mise/shims/pi" \
    "$HOME/.local/bin/pi" \
    "$HOME/.bun/bin/pi" \
    /usr/local/bin/pi \
    /opt/homebrew/bin/pi \
    /usr/bin/pi
}

PI_BIN_RESOLVED=""
PI_CHANNEL=""
pi_bin() {  # prints the answering binary, empty when there is none
  [ -n "$PI_BIN_RESOLVED" ] && { printf '%s' "$PI_BIN_RESOLVED"; return 0; }
  if [ -n "${PI_BIN:-}" ]; then
    if [ -x "$PI_BIN" ]; then PI_BIN_RESOLVED="$PI_BIN"; PI_CHANNEL="PI_BIN"; printf '%s' "$PI_BIN_RESOLVED"; return 0; fi
    printf 'catalog: PI_BIN=%s is not executable\n' "$PI_BIN" >&2
    return 1
  fi
  local c
  if c="$(command -v pi 2>/dev/null)" && [ -n "$c" ]; then
    PI_BIN_RESOLVED="$c"; PI_CHANNEL="PATH"; printf '%s' "$c"; return 0
  fi
  while IFS= read -r c; do
    if [ -x "$c" ]; then PI_BIN_RESOLVED="$c"; PI_CHANNEL="probed"; printf '%s' "$c"; return 0; fi
  done < <(pi_channels)
  return 1
}

read_catalog() {  # prints raw `pi --list-models`
  local out bin
  bin="$(pi_bin)" || return 1
  out="$("$bin" --list-models 2>/dev/null)" || return 1
  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
}

toon_table() {
  read_catalog | awk '
    NR==1 { next }                       # the header line
    NF>=2 {
      n++; prov[n]=$1; model[n]=$2;
      ctx[n]=(NF>=3?$3:""); out[n]=(NF>=4?$4:"")
    }
    END {
      printf "catalog[%d]{provider,model,context,max_out}:\n", n
      for (i=1;i<=n;i++) printf "  \"%s\",\"%s\",\"%s\",\"%s\"\n", prov[i], model[i], ctx[i], out[i]
    }'
}

providers() {
  read_catalog | awk '
    NR==1 { next }
    NF>=2 { c[$1]++ }
    END {
      n=0; for (p in c) n++;
      printf "providers[%d]{provider,models}:\n", n
      for (p in c) printf "  \"%s\",\"%d\"\n", p, c[p]
    }' | ( read -r hdr; printf '%s\n' "$hdr"; sort )
}

# ── the lane state (plan 437) ─────────────────────────────────────────────────
# A lane is the provider a model rides on: `claude` for the Claude Code CLI, else the
# provider prefix (`opencode-go`, `llama-swap`, ...). State lives in the home's state shelf,
# NOT in the seat's private BROKK_STATE_OVERRIDE (every dispatcher must read the same fact):
#   up | capped (with a reset time) | absent | signed-in-as (with the account in detail)
# The dispatcher records the first refusal; eindri-start reads it before seating and holds
# the errand until the lane opens.
_lane_file() {
  local f="${YMIR_MODEL_LANES_FILE:-}"
  if [ -z "$f" ]; then
    if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
      local _c _d
      _d="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
      for _c in "$_d/../vault/hoard-lib.sh" "$_d/../../vault/hoard-lib.sh"; do
        [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
      done
    fi
    local _st=""
    if command -v hoard_state_dir >/dev/null 2>&1; then hoard_state_dir _st 2>/dev/null || true; fi
    if [ -z "$_st" ]; then
      local _h=""
      command -v ymir_home_root >/dev/null 2>&1 && ymir_home_root _h 2>/dev/null || true
      _st="${YMIR_STATE_DIR:-${_h:+$_h/state}}"
    fi
    [ -n "$_st" ] || _st="${TMPDIR:-/tmp}/ymir-state"
    f="$_st/model-lanes.json"
  fi
  printf '%s' "$f"
}

_lane_py() {  # <file> <verb> [args...] — the one reader/writer of model-lanes.json
  python3 - "$@" <<'PY'
import datetime as dt, json, os, re, sys
path, verb = sys.argv[1], sys.argv[2]
args = sys.argv[3:]
now = dt.datetime.now(dt.timezone.utc)

def load():
    try:
        doc = json.load(open(path, encoding="utf-8"))
        return doc if isinstance(doc, dict) else {}
    except (OSError, ValueError):
        return {}

def iso(t):
    return t.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

def parse_time(text):
    text = str(text or "").strip()
    if not text:
        return None
    if re.fullmatch(r"\d+(?:\.\d+)?", text):
        return float(text)
    m = re.fullmatch(r"\+(\d+(?:\.\d+)?)([smhd])", text)
    if m:
        n = float(m.group(1)) * {"s": 1, "m": 60, "h": 3600, "d": 86400}[m.group(2)]
        return now.timestamp() + n
    try:
        d = dt.datetime.fromisoformat(text.replace("Z", "+00:00"))
        if d.tzinfo is None:
            d = d.replace(tzinfo=dt.timezone.utc)
        return d.timestamp()
    except ValueError:
        return None

def deadline(rec):
    u = rec.get("until_epoch")
    if isinstance(u, (int, float)):
        return float(u)
    return parse_time(rec.get("until", "")) or 0.0

def norm(rec):
    rec = dict(rec or {})
    state = str(rec.get("state") or "up")
    if state == "capped" and deadline(rec) and deadline(rec) <= now.timestamp():
        return {"state": "up", "until": "", "until_epoch": None, "detail": "", "updated": rec.get("updated", "")}
    rec["state"] = state
    return rec

def emit_row(lane, rec):
    rec = norm(rec)
    state = rec.get("state", "up")
    until = rec.get("until", "") if state == "capped" else ""
    detail = rec.get("detail", "")
    print('lane_state[1]{lane,state,until,detail}:')
    print("  " + ",".join(json.dumps(x, ensure_ascii=False) for x in (lane, state, until, detail)))

def save(doc):
    d = os.path.dirname(path) or "."
    os.makedirs(d, exist_ok=True)
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(doc, fh, indent=2, sort_keys=True)
        fh.write("\n")
    os.replace(tmp, path)

doc = load()
if verb == "get":
    lane = args[0]
    emit_row(lane, doc.get(lane, {"state": "up"}))
    sys.exit(0)
if verb == "list":
    rows = [(lane, norm(rec)) for lane, rec in sorted(doc.items())]
    print(f"lanes[{len(rows)}]{{lane,state,until,detail}}:")
    for lane, rec in rows:
        state = rec.get("state", "up")
        until = rec.get("until", "") if state == "capped" else ""
        print("  " + ",".join(json.dumps(x, ensure_ascii=False) for x in (lane, state, until, rec.get("detail", ""))))
    sys.exit(0)
if verb == "open":
    lane = args[0]
    rec = norm(doc.get(lane, {"state": "up"}))
    state = rec.get("state", "up")
    sys.exit(0 if state not in ("capped", "absent") else 1)
if verb == "set":
    lane, state = args[0], args[1]
    if state not in ("up", "capped", "absent", "signed-in-as"):
        print(f"catalog: unknown lane state '{state}' (want up|capped|absent|signed-in-as)", file=sys.stderr)
        sys.exit(2)
    if not re.fullmatch(r"[A-Za-z0-9._-]+", lane):
        print(f"catalog: invalid lane name '{lane}'", file=sys.stderr)
        sys.exit(2)
    until_s, detail, until_epoch = "", "", None
    i = 2
    while i < len(args):
        if args[i] == "--until" and i + 1 < len(args):
            until_s = args[i+1]; i += 2
        elif args[i] == "--detail" and i + 1 < len(args):
            detail = args[i+1]; i += 2
        else:
            i += 1
    if state == "capped":
        if not until_s:
            print("catalog: lane state capped needs --until <time|epoch|+Ns>", file=sys.stderr)
            sys.exit(2)
        epoch = parse_time(until_s)
        if epoch is None:
            print(f"catalog: --until '{until_s}' is not an ISO time, epoch or +Ns", file=sys.stderr)
            sys.exit(2)
        until_epoch = epoch
        until_s = iso(dt.datetime.fromtimestamp(epoch, tz=dt.timezone.utc))
    rec = {"state": state, "until": until_s if state == "capped" else "",
           "until_epoch": until_epoch, "detail": detail if state != "up" else "",
           "updated": iso(now)}
    doc[lane] = rec
    save(doc)
    emit_row(lane, rec)
    sys.exit(0)
if verb == "refusal":
    lane = args[0]
    rest = args[1:]
    text, explicit_until, detail = "", "", ""
    i = 0
    while i < len(rest):
        if rest[i] == "--text" and i + 1 < len(rest):
            text = rest[i+1]; i += 2
        elif rest[i] == "--text-file" and i + 1 < len(rest):
            try:
                text = open(rest[i+1], encoding="utf-8", errors="replace").read()
            except OSError:
                text = ""
            i += 2
        elif rest[i] == "--until" and i + 1 < len(rest):
            explicit_until = rest[i+1]; i += 2
        elif rest[i] == "--detail" and i + 1 < len(rest):
            detail = rest[i+1]; i += 2
        else:
            i += 1
    if text == "-":
        text = os.environ.get("YMIR_LANE_REFUSAL_TEXT", "")
        if not text:
            try:
                text = sys.stdin.read()
            except Exception:
                text = ""
    low = text.lower()
    patterns = [r"weekly limit", r"usage limit", r"rate[ -]?limit", r"quota", r"too many requests",
                r"\b429\b", r"gousagelimiterror", r"hit your[^.\n]{0,30}limit", r"limit (?:has been )?reached",
                r"out of credit", r"insufficient credit", r"credit balance", r"exceeded your"]
    if not any(re.search(p, low) for p in patterns):
        sys.exit(1)
    if not detail:
        snippet = re.sub(r"\s+", " ", text).strip()[:160]
        detail = snippet
    until_epoch = None
    if explicit_until:
        until_epoch = parse_time(explicit_until)
    if until_epoch is None:
        m = re.search(r"(?:try again|resets?|retry|available again)[^0-9]{0,20}in\s+(\d+)\s*(second|minute|hour|day)s?", low)
        if m:
            mult = {"second": 1, "minute": 60, "hour": 3600, "day": 86400}[m.group(2)]
            until_epoch = now.timestamp() + int(m.group(1)) * mult
    if until_epoch is None:
        m = re.search(r"retry[- ]after[:\s]+(\d+)", low)
        if m:
            until_epoch = now.timestamp() + int(m.group(1))
    if until_epoch is None:
        m = re.search(r"20\d\d-\d\d-\d\d[T ]\d\d:\d\d(?::\d\d)?(?:Z|[+-]\d\d:\d\d)?", text)
        if m:
            until_epoch = parse_time(m.group(0).replace(" ", "T"))
    if until_epoch is None:
        m = re.search(r"reset(?:s)?\s+(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?", low)
        if m:
            hh = int(m.group(1)) % 12 if m.group(3) else int(m.group(1))
            if m.group(3) == "pm":
                hh += 12
            mm = int(m.group(2) or 0)
            local = dt.datetime.now().astimezone()
            cand = local.replace(hour=hh, minute=mm, second=0, microsecond=0)
            if cand <= local:
                cand += dt.timedelta(days=1)
            until_epoch = cand.timestamp()
    if until_epoch is None:
        until_epoch = now.timestamp() + 24 * 3600
    rec = {"state": "capped", "until": iso(dt.datetime.fromtimestamp(until_epoch, tz=dt.timezone.utc)),
           "until_epoch": until_epoch, "detail": detail, "updated": iso(now)}
    doc[lane] = rec
    save(doc)
    print("lane_refusal[1]{lane,state,until,detail}:")
    print("  " + ",".join(json.dumps(x, ensure_ascii=False) for x in (lane, "capped", rec["until"], detail)))
    sys.exit(0)
print("catalog: internal lane verb error", file=sys.stderr)
sys.exit(2)
PY
}

# The nearest listed model, for a refusal that tells the caller what THIS seat can serve.
_allowed_claude_models() {
  local allow
  allow="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/model-allow.sh"
  [ -x "$allow" ] || return 0
  "$allow" list 2>/dev/null | awk -F'"' '/^  "/ && NF>=3 && $2 !~ /\*/ {print $2}' | grep -E '^claude/' || true
}

_is_claude_model() {  # <model> [harness] — a Claude model spelling the allow-list judges
  local m="${1-}" h="${2-}"
  case "$m" in
    claude/*|anthropic/*|opus|sonnet|haiku|fable|claude-*) return 0 ;;
  esac
  [ "$h" = claude ]
}

_claude_model_allowed() {  # <model>
  local allow m="$1"
  allow="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/model-allow.sh"
  [ -x "$allow" ] || return 1
  "$allow" check "$m" --harness claude >/dev/null 2>&1
}

_catalog_tokens() {
  read_catalog 2>/dev/null | awk 'NR>1 && NF>=2 {print $1"/"$2}' || true
}

_nearest_model() {  # <want>
  local want="${1-}" cands
  cands="$( { _catalog_tokens; _allowed_claude_models; } | sort -u )"
  python3 - "$want" "$cands" <<'PY'
import difflib, sys
want = sys.argv[1]
cands = [x.strip() for x in sys.argv[2].splitlines() if x.strip()]
if not cands:
    sys.exit(0)
if want.startswith(("anthropic/", "claude/")):
    bare = want.split("/", 1)[1]
    for prefix in ("claude/", "anthropic/"):
        if prefix + bare not in cands:
            cands.append(prefix + bare)
exact = difflib.get_close_matches(want, cands, n=1, cutoff=0.0)
print(exact[0] if exact else cands[0])
PY
}

_has_model() {  # <model> [harness] — 0 listed, 1 not
  local want="${1-}" h="${2-}"
  if read_catalog 2>/dev/null | awk -v w="$want" 'NR>1 && ($1"/"$2)==w {found=1} END{exit(found?0:1)}'; then
    return 0
  fi
  if _is_claude_model "$want" "$h" && _claude_model_allowed "$want"; then return 0; fi
  return 1
}

case "${1:-}" in
  ""|list) toon_table ;;
  --providers) providers ;;
  --price)
    [ -n "${2-}" ] || { printf 'error: --price needs <provider/model>\n' >&2; exit 2; }
    python3 - "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}" "$2" <<'PY'
import json, sys
home, want = sys.argv[1], sys.argv[2]
provider, _, model = want.partition("/") if "/" in want else ("", "", want)
rows = []
for name in ("models.json", "models-store.json"):
    try:
        doc = json.load(open(f"{home}/{name}"))
    except (OSError, ValueError):
        continue
    for prov, body in (doc.get("providers") or doc).items():
        for row in (body.get("models") if isinstance(body, dict) else None) or []:
            if isinstance(row, dict) and row.get("cost") and row.get("id") in (model, want):
                rows.append((0 if prov == provider else 1 if prov == "anthropic" else 2, len(rows), row["cost"]))
if not rows:
    sys.exit(f"catalog: no price for {want} — the loop counts it as unpriced")
cost = min(rows)[2]
print("price[1]{model,input,output,cacheRead,cacheWrite}:")
print('  "%s",' % want + ",".join(str(cost.get(k, 0)) for k in ("input", "output", "cacheRead", "cacheWrite")))
PY
    ;;
  --has)
    want="${2-}"
    [ -n "$want" ] || { printf 'error: --has needs <provider/model>\n' >&2; exit 2; }
    if _has_model "$want"; then
      printf 'has[1]{model,state,nearest}:\n  "%s","listed",""\n' "$want"; exit 0
    fi
    nearest="$(_nearest_model "$want" 2>/dev/null || true)"
    printf 'has[1]{model,state,nearest}:\n  "%s","NOT IN THE CATALOG","%s"\n' "$want" "$nearest"
    printf 'help: this machine cannot serve %s — nearest listed model: %s\n' "$want" "${nearest:-none}"
    printf 'help: catalog.sh --providers — a model this machine cannot serve is a refusal, not a guess\n' >&2
    exit 1 ;;
  --nearest)
    want="${2-}"
    [ -n "$want" ] || { printf 'error: --nearest needs <provider/model>\n' >&2; exit 2; }
    nearest="$(_nearest_model "$want" 2>/dev/null || true)"
    printf 'nearest[1]{model,nearest}:\n  "%s","%s"\n' "$want" "$nearest"
    [ -n "$nearest" ] || exit 1 ;;
  --require)
    want="${2-}"; req_harness=""
    [ -n "$want" ] || { printf 'error: --require needs <model> [--harness h]\n' >&2; exit 2; }
    shift 2 || true
    while [ $# -gt 0 ]; do
      case "$1" in
        --harness) req_harness="${2-}"; shift 2 ;;
        --harness=*) req_harness="${1#--harness=}"; shift ;;
        *) printf 'error: unknown --require flag %s\n' "$1" >&2; exit 2 ;;
      esac
    done
    if _has_model "$want" "$req_harness"; then
      printf 'model_required[1]{model,state,nearest}:\n  "%s","listed",""\n' "$want"; exit 0
    fi
    nearest="$(_nearest_model "$want" 2>/dev/null || true)"
    printf 'model_required[1]{model,state,nearest}:\n  "%s","REFUSED","%s"\n' "$want" "$nearest"
    printf 'refused: model %s is not in the catalogue (bin/model/catalog.sh); nearest listed model: %s\n' "$want" "${nearest:-none}" >&2
    printf 'help: pass a model this seat lists — bin/model/catalog.sh --providers\n' >&2
    exit 1 ;;
  --lane-of)
    [ $# -ge 2 ] || { printf 'error: --lane-of <harness> [model]\n' >&2; exit 2; }
    lane_harness="${2-}"; lane_model="${3-}"
    if [ $# -eq 2 ] || [ "$lane_harness" = "claude" ]; then
      lane="claude"
    else
      case "$lane_model" in
        */*) lane="${lane_model%%/*}" ;;
        *) lane="$lane_harness" ;;
      esac
    fi
    printf '%s\n' "$lane" ;;
  --lane-state)
    lane="${2-}"; [ -n "$lane" ] || { printf 'error: --lane-state needs <lane>\n' >&2; exit 2; }
    _lane_py "$(_lane_file)" get "$lane" ;;
  --lanes)
    _lane_py "$(_lane_file)" list ;;
  --lane-open)
    lane="${2-}"; [ -n "$lane" ] || { printf 'error: --lane-open needs <lane>\n' >&2; exit 2; }
    _lane_py "$(_lane_file)" open "$lane" ;;
  --lane-set)
    lane="${2-}"; state="${3-}"
    [ -n "$lane" ] && [ -n "$state" ] || { printf 'error: --lane-set needs <lane> <state> [--until <time>] [--detail <text>]\n' >&2; exit 2; }
    shift 3 || true
    _lane_py "$(_lane_file)" set "$lane" "$state" "$@" ;;
  --lane-refusal)
    lane="${2-}"; [ -n "$lane" ] || { printf 'error: --lane-refusal needs <lane> [--text <text>] [--until <time>]\n' >&2; exit 2; }
    shift 2 || true
    _lane_py "$(_lane_file)" refusal "$lane" "$@" ;;
  --which-pi)
    # Called in THIS shell (not a subshell) so the resolved globals survive.
    if pi_bin >/dev/null; then bin="$PI_BIN_RESOLVED"
      printf 'catalog_pi[1]{path,channel,version}:\n  "%s","%s","%s"\n' "$bin" "$PI_CHANNEL" \
        "$("$bin" --version 2>/dev/null | head -1 | tr -d '"')"
      exit 0
    fi
    printf 'catalog_pi[1]{path,channel,version}:\n  "","none",""\n' >&2
    printf 'error: no pi on PATH and none on the documented channels\n' >&2
    printf 'help: name yours with PI_BIN=/path/to/pi — this door never installs one\n' >&2
    exit 1 ;;
  --check)
    pi_bin >/dev/null 2>&1 || true   # resolve in THIS shell so the channel is reportable
    if read_catalog >/dev/null; then
      n="$(read_catalog | awk 'NR>1 && NF>=2' | wc -l)"
      printf 'check{catalog}:\n  pi catalogue readable                 PASS -> %s models\n  pi resolved by                        %s -> %s\n' "$n" "${PI_CHANNEL:-unknown}" "${PI_BIN_RESOLVED:-unknown}"
      exit 0
    fi
    printf 'check{catalog}:\n  pi catalogue readable                 FAIL\n' >&2
    printf 'error: this machine cannot say what it can serve — `pi --list-models` answered nothing\n' >&2
    printf 'tried: PATH, then %s\n' "$(pi_channels | tr '\n' ' ')" >&2
    printf 'help: name yours with PI_BIN=/path/to/pi; a machine that cannot answer this must say so loudly, never serve a guess\n' >&2
    exit 1 ;;
  -h|--help) usage ;;
  *) printf 'error: unknown verb %s\n' "$1" >&2; usage >&2; exit 2 ;;
esac
