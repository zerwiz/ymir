#!/usr/bin/env bash
# test_ymir_app_no_relaunch.sh — ymir-app never runs an app's start.sh from inside that app's own launch
# (2026-12-03). An installed app whose start.sh hands back to `ymir-app <app>` once its hall answers used to
# loop forever: ymir-app exec'd start.sh, start.sh exec'd ymir-app, about 160 processes a second per click.
#
# Everything is fenced under one temp dir: a fake pin, a fake apps home, a fake electron.sh. Nothing real runs.
#
#   · an Electron-view app (odrerir) that calls back ends in the window opener, once, within a second
#   · any other app that calls back ends with exit 4 and a plain line, within a second
#   · the start.sh runs exactly once in each case
#   · a plain launch still runs the app's start.sh (the door is not closed, only the loop)
#
# Exit: 0 every case held · 1 a case failed.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ymir-app-relaunch.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

pin="$TMP/pin"; data="$TMP/data"; bin="$TMP/bin"; log="$TMP/log"
mkdir -p "$pin/apps" "$pin/scripts" "$bin"
cp "$ROOT/bin/desktop/ymir-app" "$bin/ymir-app"; chmod +x "$bin/ymir-app"
printf '#!/usr/bin/env bash\nprintf "window %%s\\n" "$*" >>"%s"\n' "$log" >"$pin/scripts/electron.sh"
for a in odrerir loopy; do
  mkdir -p "$data/ymir-apps/$a/current"
  # the app's start: its hall "already answers", so it hands straight back to ymir-app, as Óðrerir's did
  printf '#!/usr/bin/env bash\nprintf "start %s\\n" >>"%s"\nexec "%s/ymir-app" %s\n' "$a" "$log" "$bin" "$a" \
    >"$data/ymir-apps/$a/current/start.sh"
  chmod +x "$data/ymir-apps/$a/current/start.sh"
done

fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }
run() {  # <app> — prints the exit code; the launch must end within a second
  : >"$log"
  env -u YMIR_APP_LAUNCHING YMIR_RUNTIME_DIR="$pin" XDG_DATA_HOME="$data" YMIR_APP_FOLLOW=0 \
    timeout 1 "$bin/ymir-app" "$1" >/dev/null 2>"$TMP/err"
  printf '%s' "$?"
}

rc="$(run odrerir)"
[ "$rc" = 0 ] && ok "odrerir's call-back ends within a second (exit 0)" || bad "odrerir launch exit $rc (124 = still looping)"
[ "$(grep -c '^start' "$log")" = 1 ] && ok "odrerir's start.sh ran once" || bad "odrerir's start.sh ran $(grep -c '^start' "$log") times"
grep -q '^window start --view odrerir' "$log" && ok "the call-back opened the window" || bad "no window line: $(head -3 "$log" | tr "\n" " ")"

rc="$(run loopy)"
[ "$rc" = 4 ] && ok "another app's call-back ends within a second (exit 4)" || bad "loopy launch exit $rc (124 = still looping)"
[ "$(grep -c '^start' "$log")" = 1 ] && ok "loopy's start.sh ran once" || bad "loopy's start.sh ran $(grep -c '^start' "$log") times"
grep -q 'already being launched' "$TMP/err" && ok "the refusal says why" || bad "no plain line on stderr"

# a plain start (no call-back) still runs the app's start.sh
printf '#!/usr/bin/env bash\nprintf "start plain %%s\\n" "${YMIR_APP_LAUNCHING:-}" >>"%s"\n' "$log" \
  >"$data/ymir-apps/loopy/current/start.sh"
rc="$(run loopy)"
[ "$rc" = 0 ] && grep -q '^start plain loopy' "$log" && ok "a plain launch runs start.sh with the mark set" \
  || bad "plain launch exit $rc, log: $(head -3 "$log" | tr "\n" " ")"

exit "$fail"
