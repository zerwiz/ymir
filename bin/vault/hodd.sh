#!/usr/bin/env bash
# hodd.sh — the Allfather's private hoard: path, init, ls, load, run, emit, get, names, tenant.
#
#   bin/vault/hodd.sh path                 # the Hoard root
#   bin/vault/hodd.sh init                 # create the layout
#   bin/vault/hodd.sh ls                   # what the Hoard holds (names, not contents)
#   bin/vault/hodd.sh load secrets/platform.env   # source a hoard env (quoted, safely)
#   bin/vault/hodd.sh run secrets/platform.env [--only A,B] -- cmd…   # in the CHILD's env
#   . bin/vault/hodd-lib.sh; hodd_load               # set them in YOUR shell
#   bin/vault/hodd.sh emit secrets/platform.env --out FILE [--only A,B]
#   bin/vault/hodd.sh get secrets/platform.env KEY --out FILE   # ONE value (multi-line safe)
#   bin/vault/hodd.sh names secrets/platform.env     # the KEY names only
#   bin/vault/hodd.sh tenant acme          # source a tenant's .env (that tenant only)
#
# NO VERB PRINTS A VALUE (P-0105). An agent reads what a command prints. `emit` and `get`
# write only to a private regular file (0600) named with --out; without it they refuse,
# whoever asks: a tty, a pipe and a capture look alike to an agent's transcript.
#
# The SEALED copy (`.age`) is the truth: when it exists it is decrypted and used, and a
# plaintext left beside it is never read — a stale sibling serving 74 keys while the vault
# held 91 is the fault of 2026-11-20. Entries are read as WHOLE ENTRIES by
# `bin/vault/envfile.py`, so a value may span lines (a PEM/OpenSSH block, a quoted value).
#
# Secrets are REFERENCED by path — `$YMIR_HOARD`, else `$YMIR_HOME`, else
# `$HOME/Documents/ymirhome`. The hoard is NEVER inside the repo (Rule 04); the
# repo's `hodd/` keeps only the guard, the README and *.example scaffolds.
set -u
# The ONE resolver (Rule 07): env -> the recorded choice -> the one default.
if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  _yh="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
  for _i in 1 2 3 4 5; do
    [ -n "$_yh" ] || break
    if [ -r "$_yh/bin/vault/hoard-lib.sh" ]; then . "$_yh/bin/vault/hoard-lib.sh"; YMIR_HOARD_LIB_LOADED=1; break; fi
    if [ -r "$_yh/hoard-lib.sh" ]; then . "$_yh/hoard-lib.sh"; YMIR_HOARD_LIB_LOADED=1; break; fi
    _yh="$(cd "$_yh/.." 2>/dev/null && pwd)"
  done
  unset _yh _i
fi
# WHICH KEY OPENS THE VAULT lives in one library (plan 342): this seat's own SSH
# identity first, the retiring `age.key` only while it still exists.
if [ -z "${YMIR_VAULT_IDENTITY_LIB_LOADED:-}" ]; then
  _yv="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
  if [ -r "$_yv/vault-identity-lib.sh" ]; then
    # shellcheck source=bin/vault/vault-identity-lib.sh
    . "$_yv/vault-identity-lib.sh"; YMIR_VAULT_IDENTITY_LIB_LOADED=1
  fi
  unset _yv
fi
if [ -z "${YMIR_HOME:-}" ] && command -v ymir_home_root >/dev/null 2>&1; then
  ymir_home_root YMIR_HOME
fi

VERSION="2.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR" && while [ ! -e "$PWD/.pi" ] || [ ! -d "$PWD/RULES" ]; do
  [ "$PWD" = / ] && break; cd ..; done; pwd)"
# shellcheck source=bin/vault/hoard-lib.sh
. "$SCRIPT_DIR/hoard-lib.sh"
hoard_root HOARD

case "${1-}" in -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  -h|--help|"") sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
ACTION="${1:-path}"; shift || true

# Source a KEY=value file through the shared whole-entry parser, with proper quoting,
# so values containing spaces — or spanning lines — survive (a plain `source` silently
# drops those lines, and a line reader truncates a PEM block to its first line).
# The entries of a resolved file into THIS process, by way of a 0600 file.
source_env() {  # <file> [name,name]
  local tmp rc
  tmp="$(mktemp)" || return 1
  if python3 "$SCRIPT_DIR/envfile.py" emit "$1" ${2:+--only "$2"} --out "$tmp"; then
    # shellcheck disable=SC1090
    . "$tmp"; rc=$?
  else
    rc=1
  fi
  rm -f "$tmp"
  return "$rc"
}

# Refused BEFORE anything is decrypted: a value has no road to stdout.
refuse_stdout() {
  printf 'error: %s prints no value — an agent reads whatever a command prints\n' "$1" >&2
  printf 'help: bin/vault/hodd.sh run <file> -- <command>   (the values go to the command)\n' >&2
  printf 'help: . bin/vault/hodd-lib.sh; hodd_load <file>   (your own shell or a script)\n' >&2
  printf 'help: … %s … --out <private file>\n' "$1" >&2
  exit 2
}

load_env() {
  local f=$1
  [ -r "$f" ] || { printf 'error: not readable: %s\n' "$f" >&2; return 1; }
  source_env "$f" \
    || { printf 'error: the entries of %s could not be read\n' "$f" >&2; return 1; }
  printf 'hodd[1]{action,file}:\n  "load","%s"\n' "$f"
}

# Resolve a secrets path: if the plaintext is absent but an .age sibling exists, decrypt
# it to a 0600 temp and hand back that path. Secrets stay encrypted at rest; the agent
# never reads ciphertext directly — it asks for the resolved path.
#
# THE KEY (plan 342). The vault is locked to the owner's GitHub SSH keys, so the reader
# opens it with THIS machine's SSH identity (~/.ssh/id_ed25519, or one named in the home's
# config/vault-recipients.yaml, or $YMIR_VAULT_IDENTITY). The retired `age.key` is still
# tried LAST while it exists, so a seat that has not yet been given a GitHub key keeps
# working through the switch instead of going dark.
age_decrypt_any() {  # <age-file> <out-file> — 0 when some identity opened it
  local src=$1 out=$2 id
  command -v age >/dev/null 2>&1 || return 1
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    if age -d -i "$id" "$src" >"$out" 2>/dev/null && [ -s "$out" ]; then return 0; fi
  done < <(vault_identity_candidates 2>/dev/null)
  return 1
}

# Resolve a secrets path to a readable file through the result var: the SEALED copy is
# decrypted to a temp, and when no sealed copy exists the plaintext is the file itself.
# Secrets stay encrypted at rest; the agent never reads ciphertext directly.
resolve_secret() {  # <file> <result-var>
  local f=$1 var=$2 tmp
  # THE SEALED COPY IS THE SOURCE OF TRUTH, and it is read ALONE.
  #
  # 2026-11-05: a plaintext left beside the .age went stale in silence and every reader
  # saw 74 keys while the vault held 77, so the mail grant read as missing.
  # 2026-11-20: the same stale plaintext was read by `hodd-set.sh` as its SOURCE, and a
  # 91-key vault was written back with 75. A fallback is how both happened.
  #
  # So when a sealed copy exists it either decrypts and is used, or this door REFUSES. It
  # never quietly serves the older plaintext, because a reader that cannot tell a stale
  # copy from the vault is a reader that reports the wrong truth as confidently as the
  # right one.
  if [ -r "$f.age" ]; then
    command -v age >/dev/null 2>&1 || { printf 'error: %s is encrypted but age is not installed\nhelp: sudo pacman -S age\n' "$f.age" >&2; return 1; }
    [ -n "$(vault_identity_candidates 2>/dev/null | head -1)" ] \
      || { printf 'error: encrypted %s and this seat holds no key that could open it\nhelp: put a key at ~/.ssh/id_ed25519, or name one in config/vault-recipients.yaml\n' "$f.age" >&2; return 1; }
    tmp="$(mktemp)"; chmod 600 "$tmp"
    age_decrypt_any "$f.age" "$tmp" \
      || { rm -f "$tmp"; printf 'error: cannot decrypt %s — this seat is not a recipient, and a plaintext beside it is NOT used in its place\nhelp: bin/vault/vault-relock.sh --check\n' "$f.age" >&2; return 1; }
    printf -v "$var" '%s' "$tmp"; return 0
  fi
  if [ -s "$f" ]; then printf -v "$var" '%s' "$f"; return 0; fi
  printf 'error: not readable: %s (and no %s.age)\n' "$f" "$f" >&2; return 1
}
case "$ACTION" in
  path)  printf '%s\n' "$HOARD" ;;
  init)
    mkdir -p "$HOARD"/{secrets,docs,tenants,identity} || exit 1
    printf 'hodd[1]{action,path}:\n  "init","%s"\n' "$HOARD" ;;
  ls)
    printf 'hodd[4]{section,path,files}:\n'
    for d in secrets docs tenants identity; do
      n="$(find "$HOARD/$d" -type f 2>/dev/null | wc -l | tr -d ' ')"
      printf '  "%s","%s",%s\n' "$d" "$HOARD/$d" "$n"
    done ;;
  load)
    f="${1:-}"; [ -n "$f" ] || { printf 'error: load needs a path under the Hoard\n' >&2; exit 2; }
    case "$f" in /*) ;; *) f="$HOARD/$f" ;; esac
    resolve_secret "$f" rf || exit 1
    load_env "$rf"
    case "$rf" in "$f") ;; *) rm -f "$rf" ;; esac ;;
  run)
    # The values go into the CHILD's environment and nowhere else.
    f="${1:-}"; [ -n "$f" ] || { printf 'error: run needs <file> [--only A,B] -- <command>\n' >&2; exit 2; }
    shift; only=""
    if [ "${1:-}" = --only ]; then only="${2:-}"; shift 2; fi
    [ "${1:-}" = -- ] && [ $# -ge 2 ] || { printf 'error: run needs -- <command>\n' >&2; exit 2; }
    shift
    case "$f" in /*) ;; *) f="$HOARD/$f" ;; esac
    resolve_secret "$f" rf || exit 1
    cmd=("$@"); plain="$f"
    source_env "$rf" "$only"; rc=$?
    case "$rf" in "$plain") ;; *) rm -f "$rf" ;; esac
    [ "$rc" = 0 ] || exit "$rc"
    exec "${cmd[@]}"
    ;;
  emit)
    # `export KEY=value` lines, quoting-safe, into a 0600 file. The value is the WHOLE
    # entry, so a multi-line secret arrives intact.
    f="${1:-}"; [ -n "$f" ] || { printf 'error: emit needs a path under the Hoard\n' >&2; exit 2; }
    shift; out=""; only=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --out) out="${2:-}"; shift; [ $# -gt 0 ] && shift ;;
        --only) only="${2:-}"; shift; [ $# -gt 0 ] && shift ;;
        *) refuse_stdout emit ;;
      esac
    done
    [ -n "$out" ] || refuse_stdout emit
    case "$f" in /*) ;; *) f="$HOARD/$f" ;; esac
    resolve_secret "$f" rf || exit 1
    python3 "$SCRIPT_DIR/envfile.py" emit "$rf" ${only:+--only "$only"} --out "$out"
    rc=$?
    case "$rf" in "$f") ;; *) rm -f "$rf" ;; esac
    exit "$rc"
    ;;
  get)
    # ONE value as it is (a token, a password, a whole armoured block), into a 0600 file.
    f="${1:-}"; k="${2:-}"
    [ -n "$f" ] && [ -n "$k" ] || { printf 'error: get needs <file> <KEY> --out <file>\n' >&2; exit 2; }
    [ "${3:-}" = --out ] && [ -n "${4:-}" ] || refuse_stdout get
    out="$4"
    case "$f" in /*) ;; *) f="$HOARD/$f" ;; esac
    resolve_secret "$f" rf || exit 1
    python3 "$SCRIPT_DIR/envfile.py" get "$rf" "$k" --out "$out"
    rc=$?
    case "$rf" in "$f") ;; *) rm -f "$rf" ;; esac
    exit "$rc"
    ;;
  names)
    # The KEY NAMES only — never a value.
    f="${1:-}"; [ -n "$f" ] || { printf 'error: names needs a path under the Hoard\n' >&2; exit 2; }
    case "$f" in /*) ;; *) f="$HOARD/$f" ;; esac
    resolve_secret "$f" rf || exit 1
    python3 "$SCRIPT_DIR/envfile.py" names "$rf"
    rc=$?
    case "$rf" in "$f") ;; *) rm -f "$rf" ;; esac
    exit "$rc"
    ;;
  tenant)
    t="${1:-}"; [ -n "$t" ] || { printf 'error: tenant needs a name\n' >&2; exit 2; }
    resolve_secret "$HOARD/tenants/$t/.env" rf || exit 1
    load_env "$rf"
    case "$rf" in "$HOARD/tenants/$t/.env") ;; *) rm -f "$rf" ;; esac ;;
  *) printf 'error: unknown action %s\nhelp: bin/vault/hodd.sh [path|init|ls|load|run|emit|get|names|tenant]\n' "$ACTION" >&2; exit 2 ;;
esac
