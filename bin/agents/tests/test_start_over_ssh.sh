#!/usr/bin/env bash
# A shell with no ~/.local/bin in PATH (ssh, cron) still finds herdr and seats through it (P-0092).
# Everything is a stand-in: herdr only records that it was asked, tmux refuses, the home is a temp dir.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home/.local/bin" "$T/home/.config" "$T/home/ymir/state" "$T/home/ymir/hodd/data" "$T/home/ymir/config" "$T/bin" "$T/proj"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/asked"\nexit 1\n' "$T" >"$T/home/.local/bin/herdr"
printf '#!/usr/bin/env bash\nexit 1\n' >"$T/bin/tmux"
chmod +x "$T/home/.local/bin/herdr" "$T/bin/tmux"
git -C "$T/proj" init -q
: >"$T/asked"
out="$(cd "$T/proj" && env -i HOME="$T/home" PATH="$T/bin:/usr/bin:/bin" XDG_CONFIG_HOME="$T/home/.config" \
  XDG_STATE_HOME="$T/home/.local/state" YMIR_HOME="$T/home/ymir" YMIR_STATE_DIR="$T/home/ymir/state" YMIR_TEST_ROOT="$T" \
  YMIR_DATA_DIR="$T/home/ymir/hodd/data" YMIR_SETTINGS_DIR="$T/home/ymir/config" \
  timeout 60 bash "$ROOT/bin/agents/eindri-start.sh" "# Task
say hello and stop" --main --kind pi --role sindri 2>&1)"
if [ -s "$T/asked" ]; then printf 'ok - herdr in ~/.local/bin is found and asked\n'; exit 0; fi
printf 'not ok - herdr was never asked:\n%s\n' "$out" | tail -12
exit 1
