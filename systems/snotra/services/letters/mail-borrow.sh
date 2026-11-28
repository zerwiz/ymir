#!/usr/bin/env bash
# mail-borrow.sh — a letter leaves when the mailbox grant lives on another seat (plan 393 P2).
#
# THE DOOR MOVES A LETTER, NEVER A TOKEN. A seat whose vault holds no grant hands the letter's SOURCE (its
# arguments and files) to a seat that holds one, over the fleet road. That seat's own `mail-send.sh` renders it,
# runs its own wards and drafts it. The grant never leaves its vault.
#
# THE GATE DOES NOT MOVE. The operator approves on the seat he is at: `snotra-approve.sh approve <id>` hashes the
# bytes fetched from the lender. `send` passes that gate here first, then the lender checks the same hash against
# the bytes it is about to send, and refuses if they differ. One word, one send, on both seats.
#
# Never called by hand: `mail-send.sh` hands over to this door when the vault holds no grant, or when a draft id
# was borrowed. It reports every borrow in the same line as the answer: grant · door · borrowed from <seat>.
#
#   mail-borrow.sh draft|raw|send|discard|status [...]   this seat borrows (arguments as for mail-send.sh)
#   mail-borrow.sh serve probe|draft|raw|discard|send    the lender's half, run over the road
#
# Which seat: the heart first, then the dev seats, read from the fleet registry (RULES/07).
set -uo pipefail
ROOT="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
MAIL="$ROOT/systems/snotra/services/letters/mail-send.sh"
APPROVE="$ROOT/systems/snotra/services/approve/snotra-approve.sh"
# shellcheck source=../../../../bin/fleet/road-lib.sh
. "$ROOT/bin/fleet/road-lib.sh"
BORROWED="${XDG_STATE_HOME:-$HOME/.local/state}/ymir/mail-borrowed"
MARK='@@YMIR_FILE@@'
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
good_id() { [[ "$1" =~ ^[A-Za-z0-9_-]+$ ]]; }

# ══ the lender's half ═════════════════════════════════════════════════════════
serve() {
  export YMIR_MAIL_BORROW=off   # a lender never borrows in turn: no loop, no chain of seats
  local verb="${1-}"; shift || true
  case "$verb" in
    probe) bash "$MAIL" status >/dev/null 2>&1 || exit 3 ;;
    raw|discard) good_id "${1-}" || die "not a draft id"; exec bash "$MAIL" "$verb" "$1" ;;
    send)
      local id="${1-}" sha="${2-}" from="${3-}"
      good_id "$id" || die "not a draft id"
      [[ "$sha" =~ ^[a-f0-9]{64}$ ]] || die "the borrowed word carries no content hash; nothing was sent"
      [[ "$from" =~ ^[A-Za-z0-9._-]+$ ]] || die "the borrowed word names no seat; nothing was sent"
      bash "$APPROVE" approve-bytes "$id" "$sha" "$from" >/dev/null || exit 1
      local rc=0
      bash "$MAIL" send "$id" || rc=$?
      # a word that did not send must not wait here for a later hand
      [ "$rc" = 0 ] || bash "$APPROVE" revoke "$id" >/dev/null 2>&1
      exit "$rc" ;;
    draft)
      local tmp; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
      cat > "$tmp/in.tar"
      # only the files this door packs: plain files under f/<n>/ and the argument list. No links, no "..".
      python3 - "$tmp/in.tar" "$tmp/x" <<'PY' || die "the letter source is not in the shape this door packs"
import re, sys, tarfile
ok = re.compile(r"^(argv|f|f/[0-9]+|f/[0-9]+/[^/]+)$")
with tarfile.open(sys.argv[1]) as tar:
    members = tar.getmembers()
    for m in members:
        if not ok.match(m.name) or m.name.endswith("/..") or not (m.isfile() or m.isdir()):
            sys.exit(1)
    tar.extractall(sys.argv[2], members=members, **({"filter": "data"} if hasattr(tarfile, "data_filter") else {}))
PY
      local -a args=(); local a
      while IFS= read -r -d '' a; do
        case "$a" in "$MARK"*) a="$tmp/x/${a#"$MARK"}" ;; esac
        args+=("$a")
      done < "$tmp/x/argv"
      bash "$MAIL" draft "${args[@]}" ;;
    *) die "serve: unknown verb: $verb" ;;
  esac
}

# ══ this seat's half ══════════════════════════════════════════════════════════
over() {  # <seconds> <user@host> <verb> [safe words...] — stdin travels with it
  local limit="$1" dest="$2"; shift 2
  local -a opts=(); road_ssh_opts opts
  local script="d=\"\${YMIR_RUNTIME_DIR:-\$HOME/ymir-runtime}/systems/snotra/services/letters/mail-borrow.sh\"; [ -f \"\$d\" ] || exit 127; exec bash \"\$d\" serve $*"
  timeout "$limit" "$(road_ssh_bin)" "${opts[@]}" "$dest" "bash -lc $(printf '%q' "$script")"
}

raise_hint() {
  if road_seats hand >/dev/null 2>&1 && python3 -c 'import json,sys
h=(json.load(open(sys.argv[1])).get("hosts") or {}).get(sys.argv[2]) or {}
sys.exit(0 if "hand" in (h.get("roles") or []) else 1)' "$(road_registry)" "$(road_self)" 2>/dev/null; then
    printf 'bin/fleet/road-up.sh --role hand'
  else
    printf 'bin/fleet/fleet-status.sh'
  fi
}

refuse() {  # <what is missing>
  printf 'mail-send: REFUSED — no mailbox grant on this seat, and %s · raise the road: %s · or give this seat its own grant: bin/mail/connect.sh google\n' \
    "$1" "$(raise_hint)" >&2
  exit 1
}

LENDER=""; DEST=""
choose_lender() {  # heart first, then the dev seats
  local seats name user tail rc why=""
  seats="$(road_seats heart,dev)" || refuse "no readable fleet registry names a seat that could hold one"
  while IFS=$'\x1f' read -r name user tail; do
    [ -n "$name" ] || continue
    if [ -z "$user" ] || [ -z "$tail" ]; then why="$why${why:+; }$name: no road in the registry"; continue; fi
    rc=0; over 40 "$user@$tail" probe </dev/null >/dev/null 2>&1 || rc=$?
    case "$rc" in
      0) LENDER="$name"; DEST="$user@$tail"; return 0 ;;
      3) why="$why${why:+; }$name: reached, holds no live grant" ;;
      127) why="$why${why:+; }$name: reached, its release has no borrow door" ;;
      *) why="$why${why:+; }$name: no road" ;;
    esac
  done <<< "$seats"
  refuse "no seat can lend one (${why:-the registry names no heart or dev seat})"
}

lender_of() {  # <draft-id> — the seat this draft lives on
  local id="$1" name="" seats n user tail
  good_id "$id" || die "not a draft id: $id"
  if [ -r "$BORROWED/$id" ]; then name="$(cat "$BORROWED/$id")"; fi
  if [ -z "$name" ]; then choose_lender; return 0; fi
  seats="$(road_seats heart,dev)" || refuse "no readable fleet registry"
  while IFS=$'\x1f' read -r n user tail; do
    if [ "$n" = "$name" ] && [ -n "$user" ] && [ -n "$tail" ]; then LENDER="$n"; DEST="$user@$tail"; return 0; fi
  done <<< "$seats"
  refuse "draft $id lives on $name, which the registry gives no road to"
}

note() { printf 'grant · door · borrowed from %s' "$LENDER"; }
lost() {  # <rc> — name a road that failed, apart from a lender that refused
  case "$1" in 124|255) refuse "the road to $LENDER did not answer" ;; *) exit "$1" ;; esac
}

borrow_draft() {
  [ -n "${tmp:-}" ] || die "no workspace"
  local -a args=(); local a flag file n=0 to="" record="" meeting=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --body|--html|--attach)
        flag="$1"; file="${2-}"; shift; [ $# -gt 0 ] && shift
        if [ -f "$file" ]; then
          n=$((n + 1)); mkdir -p "$tmp/f/$n" && cp -- "$file" "$tmp/f/$n/" || die "could not read $file"
          args+=("$flag" "${MARK}f/$n/$(basename -- "$file")")
        elif [ "$flag" = --attach ]; then
          die "attachment not found on this seat: $file"
        else
          args+=("$flag" "$file")
        fi ;;
      --to) to="${2-}"; shift; [ $# -gt 0 ] && shift ;;
      --from-record) record="${2-}"; shift; [ $# -gt 0 ] && shift ;;
      --meeting-dir) meeting="${2-}"; shift; [ $# -gt 0 ] && shift ;;
      *) args+=("$1"); shift ;;
    esac
  done
  # a record and a meeting folder live on THIS seat: they are read and judged here, and only the answer travels
  if [ -n "$record" ]; then
    [ -r "$record" ] || die "record not readable: $record"
    local extra; extra="$(python3 -c 'import json,sys;d=json.load(open(sys.argv[1]));print(",".join(p["email"] for p in d.get("participants",[]) if p.get("email")))' "$record")" \
      || die "the record could not be parsed: $record"
    [ -n "$extra" ] && to="${to:+$to,}$extra"
  fi
  if [ -n "$meeting" ] && [ -x "$ROOT/bin/gates/guards/sensitive-gate.sh" ]; then
    "$ROOT/bin/gates/guards/sensitive-gate.sh" "$meeting" --surface email --to "$to" >/dev/null 2>&1 \
      || die "sensitive gate refused this meeting for email"
  fi
  [ -n "$to" ] && args+=(--to "$to")
  printf '%s\0' "${args[@]}" > "$tmp/argv"
  local -a pack=(argv); [ -d "$tmp/f" ] && pack+=(f)
  choose_lender
  local out rc=0
  out="$(tar -C "$tmp" -cf - "${pack[@]}" | over 300 "$DEST" draft)" || rc=$?
  [ "$rc" = 0 ] || lost "$rc"
  local kind id rest
  IFS=$'\t' read -r kind id rest <<< "$(printf '%s\n' "$out" | grep -E '^(draft|eml)'$'\t' | tail -1)"
  case "$kind" in
    draft)
      good_id "$id" || die "$LENDER answered with no draft id"
      mkdir -p "$BORROWED" && printf '%s\n' "$LENDER" > "$BORROWED/$id" || die "draft $id was made on $LENDER, but this seat could not record where it lives"
      printf 'draft\t%s\t%s\t%s\n' "$id" "$rest" "$(note)" ;;
    eml) printf 'eml\t%s\t%s\n' "$id" "$(note)" ;;
    *) die "$LENDER answered with no draft" ;;
  esac
}

borrow_send() {
  local id="${1-}"; [ -n "$id" ] || die "send needs a draft id"
  lender_of "$id"
  # THE WORD FIRST, here, on the bytes the lender holds now.
  bash "$APPROVE" gate mail "$id" >/dev/null || die "send refused for draft $id — the operator's word is missing, stale, or already spent; nothing was sent"
  local sha; sha="$(bash "$APPROVE" word-of "$id")" || die "the approval for $id carries no content hash; nothing was sent"
  local out rc=0
  out="$(over 180 "$DEST" send "$id" "$sha" "$(road_self | tr -cd 'A-Za-z0-9._-')" </dev/null)" || rc=$?
  case "$rc" in
    0) ;;
    124|255)
      # the road broke mid-send: the letter may have left. The word is spent, so nobody sends it twice.
      bash "$APPROVE" consume mail "$id" >/dev/null 2>&1
      die "the road to $LENDER broke during the send — the letter MAY have left. Look in the sent mail on $LENDER before approving anything again" ;;
    *) die "$LENDER refused or failed to send draft $id; nothing is recorded as sent" ;;
  esac
  bash "$APPROVE" consume mail "$id" >/dev/null || printf 'warning: the approval was not marked spent — a replay would be possible\n' >&2
  printf 'sent\t%s\t%s\n' "$(printf '%s\n' "$out" | sed -n 's/^sent\t//p' | head -1)" "$(note)"
  rm -f "$BORROWED/$id"
}

main() {
  local verb="${1-}"; shift || true
  case "$verb" in
    serve) serve "$@" ;;
    draft) tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT; borrow_draft "$@" ;;
    raw)
      local id="${1-}"; [ -n "$id" ] || die "raw needs a draft id"
      lender_of "$id"; local rc=0; over 120 "$DEST" raw "$id" </dev/null || rc=$?
      [ "$rc" = 0 ] || lost "$rc" ;;
    send) borrow_send "$@" ;;
    discard)
      local id="${1-}"; [ -n "$id" ] || die "discard needs a draft id"
      lender_of "$id"; local out rc=0; out="$(over 60 "$DEST" discard "$id" </dev/null)" || rc=$?
      [ "$rc" = 0 ] || lost "$rc"
      rm -f "$BORROWED/$id"; printf '%s\t%s\n' "$out" "$(note)" ;;
    status) choose_lender; printf 'gmail\tready\t%s\n' "$(note)" ;;
    *) die "usage: mail-borrow.sh draft|raw|send|discard|status | serve <verb>" ;;
  esac
}
main "$@"
