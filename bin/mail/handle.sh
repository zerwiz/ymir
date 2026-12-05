#!/usr/bin/env bash
# handle.sh — the operator's own marks on a mail thread: done (with one line how), read, and their undo.
#
# WHY THIS EXISTS. The lanes (threads.sh) close a thread when a letter answered it or evidence.yaml names what
# closed it. Neither covers "I handled it by phone" or "I have read it", so a thread he dealt with sat in
# *needs you* for months, and the hall's Done button called this door before it existed. This is that door.
#
# IT APPENDS. Every mark is one JSON line in the home's memory/mail/marks.jsonl. Nothing is deleted or edited:
# an undo is a new line, and the newest line for a thread wins (RULES/06, append-only). The store
# (messages.jsonl) is never touched, so an import can never overwrite a mark, and a mark never changes a message.
#
# A MARK IS A MOMENT. threads.sh honours a mark only while no inbound message is newer than it: a thread marked
# done that gets a new letter is open again, and a thread marked read that gets a new unread letter is unread.
#
# It cannot touch Gmail: the import's grant is read-only. "Read" is the house's own mark, said as such.
#
#   handle.sh done   THREAD [HOW…]   close the thread; HOW is one line ("answered by phone"), default "handled"
#   handle.sh undo   THREAD          take the done mark back (the thread returns to its lane)
#   handle.sh read   THREAD          mark the thread read in the house
#   handle.sh unread THREAD          take the read mark back
#   handle.sh list   [--json]        every thread's standing marks
#   options: --by NAME (who marked it; default "operator") · --marks FILE (a fixture; default the home's file)
#
# Exit: 0 ok · 1 error · 2 usage.
set -uo pipefail
VERSION="1.0.0"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() { sed -n '2,/^set -uo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; }
die() { printf 'handle: %s\n' "$*" >&2; exit 1; }

if [ -z "${YMIR_HOARD_LIB_LOADED:-}" ]; then
  for _c in "$ROOT/bin/vault/hoard-lib.sh" "$ROOT/../vault/hoard-lib.sh"; do
    [ -r "$_c" ] && { . "$_c"; YMIR_HOARD_LIB_LOADED=1; break; }
  done
fi

BY="operator"; MARKS=""; JSON=0; ARGS=()
while [ $# -gt 0 ]; do case "$1" in
  -h|--help|help) usage; exit 0 ;;
  -v|-V|--version) printf '%s\n' "$VERSION"; exit 0 ;;
  --by) BY="${2-}"; shift 2 ;;
  --marks) MARKS="${2-}"; shift 2 ;;
  --json) JSON=1; shift ;;
  *) ARGS+=("$1"); shift ;;
esac; done
[ ${#ARGS[@]} -ge 1 ] || { usage >&2; exit 2; }
CMD="${ARGS[0]}"

if [ -z "$MARKS" ]; then
  MARKS="${YMIR_MAIL_MARKS:-}"
  if [ -z "$MARKS" ]; then
    HOARD="${YMIR_HOARD:-}"
    command -v hoard_root >/dev/null 2>&1 && hoard_root HOARD
    [ -n "$HOARD" ] || die "no home: set YMIR_HOME, or pass --marks FILE"
    MARKS="$HOARD/memory/mail/marks.jsonl"
  fi
fi

case "$CMD" in
  done|undo|read|unread)
    THREAD="${ARGS[1]-}"
    [[ "$THREAD" =~ ^[A-Za-z0-9_-]{4,64}$ ]] || { printf 'handle: %s wants a thread key (4–64 of A-Z a-z 0-9 _ -)\n' "$CMD" >&2; exit 2; }
    HOW="${ARGS[*]:2}"
    [ "$CMD" = done ] && [ -z "$HOW" ] && HOW="handled"
    mkdir -p "$(dirname "$MARKS")" || die "cannot make the marks folder"
    exec 9>>"$MARKS" || die "the marks file is not writable"
    flock -w 10 9 || die "the marks file is held by another writer"
    HANDLE_CMD="$CMD" HANDLE_THREAD="$THREAD" HANDLE_HOW="$HOW" HANDLE_BY="$BY" python3 - >&9 <<'PY' || die "the mark was not written"
import json, os
from datetime import datetime, timezone
how = " ".join(os.environ.get("HANDLE_HOW", "").split())[:200]
by = " ".join(os.environ.get("HANDLE_BY", "").split())[:60] or "operator"
row = {"thread": os.environ["HANDLE_THREAD"], "mark": os.environ["HANDLE_CMD"],
       "at": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"), "by": by}
if how:
    row["how"] = how
print(json.dumps(row, ensure_ascii=False))
PY
    case "$CMD" in
      done)   printf 'handle: thread %s marked done — %s\n' "$THREAD" "$HOW" ;;
      undo)   printf 'handle: thread %s is back in its lane (done mark taken back)\n' "$THREAD" ;;
      read)   printf 'handle: thread %s marked read in the house (Gmail is not touched: the grant is read-only)\n' "$THREAD" ;;
      unread) printf 'handle: thread %s marked unread again\n' "$THREAD" ;;
    esac
    ;;
  list)
    [ -e "$MARKS" ] || { [ "$JSON" = 1 ] && printf '{"marks":{}}\n' || printf 'handle: no marks yet\n'; exit 0; }
    HANDLE_MARKS="$MARKS" HANDLE_JSON="$JSON" python3 - <<'PY'
import json, os
standing = {}
with open(os.environ["HANDLE_MARKS"], encoding="utf-8", errors="replace") as fh:
    for line in fh:
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if not isinstance(row, dict) or not row.get("thread"):
            continue
        s = standing.setdefault(row["thread"], {})
        m = row.get("mark")
        if m == "done":
            s["done"] = {"at": row.get("at"), "how": row.get("how", ""), "by": row.get("by", "")}
        elif m == "undo":
            s.pop("done", None)
        elif m == "read":
            s["read"] = {"at": row.get("at")}
        elif m == "unread":
            s.pop("read", None)
standing = {k: v for k, v in standing.items() if v}
if os.environ.get("HANDLE_JSON") == "1":
    print(json.dumps({"marks": standing}, ensure_ascii=False))
else:
    for k, v in sorted(standing.items()):
        bits = []
        if "done" in v:
            bits.append(f"done {v['done']['at']} — {v['done']['how']}")
        if "read" in v:
            bits.append(f"read {v['read']['at']}")
        print(f"{k}  " + " · ".join(bits))
PY
    ;;
  *) printf 'handle: unknown command: %s\n' "$CMD" >&2; usage >&2; exit 2 ;;
esac
