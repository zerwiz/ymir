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
#   catalog.sh --has <provider/model>   exit 0 when the pair is listed, 1 when it is not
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

usage() { sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; }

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
    if read_catalog | awk -v w="$want" 'NR>1 && ($1"/"$2)==w {found=1} END{exit(found?0:1)}'; then
      printf 'has[1]{model,state}:\n  "%s","listed"\n' "$want"; exit 0
    fi
    printf 'has[1]{model,state}:\n  "%s","NOT IN THE CATALOG"\n' "$want"
    printf 'help: catalog.sh --providers — and a model this machine cannot serve is a refusal, not a guess\n' >&2
    exit 1 ;;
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
