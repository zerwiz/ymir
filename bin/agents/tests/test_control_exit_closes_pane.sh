#!/usr/bin/env bash
# `eindri-control.sh exit <errand-id>` closes the errand's pane, not a pane named like the errand (P-0138).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/fake" "$T/state" "$T/home" "$T/wt" "$T/other"
cat > "$T/fake/herdr" <<'H'
#!/usr/bin/env bash
case "$1 $2" in
  "pane list") printf '{"result":{"panes":[{"pane_id":"w9:p1","cwd":"%s"},{"pane_id":"w9:p2","cwd":"%s"}]}}\n' "$T/wt" "$T/other" ;;
  "pane close") printf '%s\n' "$3" >> "$T/closed" ;;
esac
H
chmod +x "$T/fake/herdr"
export T PATH="$T/fake:$PATH" BROKK_STATE_OVERRIDE="$T/state" YMIR_HOME="$T/home" XDG_STATE_HOME="$T/xdg"
fail=0
run() {  # <errand> <meta-pane> <want-closed> <what>
  printf 'id=%s\nworktree=%s\nseat_pane=%s\n' "$1" "$T/wt" "$2" > "$T/state/$1.meta"
  : > "$T/closed"
  bash "$ROOT/bin/agents/eindri-control.sh" exit "$1" >/dev/null 2>&1
  if [ "$(cat "$T/closed")" = "$3" ]; then printf 'ok - %s\n' "$4"
  else printf 'not ok - %s: closed "%s", wanted "%s"\n' "$4" "$(cat "$T/closed")" "$3"; fail=1; fi
}
run errand-a w9:p1 w9:p1 "the errand's recorded pane is closed"
# the recorded id now belongs to a seat standing elsewhere: it is left alone
run errand-b w9:p2 errand-b "a pane given to another seat is not closed"
exit "$fail"
