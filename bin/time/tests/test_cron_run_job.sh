#!/usr/bin/env bash
# test_cron_run_job.sh — a Nornir row runs the tree its clock runs, whatever a login profile exports (2026-12-12).
# The heart's ~/.profile exported BROKK_ROOT_OVERRIDE=$HOME/ymir (a working tree), and `bash -lc` let it win over the
# scheduler's pin, so the nightly compliance round judged a stale branch. Scratch HOME; no real profile is read.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
RUN="$ROOT/bin/time/cron-run-job.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
mkdir -p "$T/pin/bin" "$T/stale" "$T/state" "$T/config"
cat >"$T/.profile" <<'P'
export BROKK_HOME="$HOME/stale" BROKK_ROOT_OVERRIDE="$HOME/stale" BROKK_STATE_OVERRIDE=/nowhere BROKK_CONFIG_OVERRIDE=/nowhere
export FROM_PROFILE=yes
cd "$HOME/stale"
P
printf '#!/usr/bin/env bash\nprintf "%%s|%%s|%%s|%%s|%%s|%%s|%%s\\n" "$BROKK_ROOT_OVERRIDE" "$BROKK_HOME" "$BROKK_STATE_OVERRIDE" "$BROKK_CONFIG_OVERRIDE" "$PWD" "${FROM_PROFILE:-}" "$*"\nexit 7\n' >"$T/pin/bin/job.sh"
chmod +x "$T/pin/bin/job.sh"
out="$(env -i PATH="$PATH" HOME="$T" bash "$RUN" "$T/pin" "$T/state" "$T/config" "$T/pin" "bin/job.sh --quiet two" 2>&1)"; rc=$?
IFS='|' read -r r h s c pwd prof args <<<"$out"
[ "$r" = "$T/pin" ] && [ "$h" = "$T/pin" ] && ok "the clock's root and home win over the profile" || no "root/home: $out"
[ "$s" = "$T/state" ] && [ "$c" = "$T/config" ] && ok "the clock's state and config win over the profile" || no "state/config: $out"
[ "$pwd" = "$T/pin" ] && ok "the row runs in the clock's tree, though the profile changed directory" || no "pwd: $out"
[ "$prof" = yes ] && ok "the login profile is still read (the tools a shell finds)" || no "profile not read: $out"
[ "$args" = "--quiet two" ] && ok "the row's own arguments reach it" || no "args: $out"
[ "$rc" = 7 ] && ok "the row's exit code is the runner's" || no "rc=$rc"
# the scheduler hands every row to this runner
grep -q 'cron-run-job.sh' "$ROOT/bin/time/nornir-cron-start.sh" && ok "the scheduler runs rows through it" || no "scheduler does not call the runner"
[ "$fail" = 0 ] && echo "test_cron_run_job: PASS" || echo "test_cron_run_job: FAIL"
exit "$fail"
