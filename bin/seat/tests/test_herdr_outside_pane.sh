#!/usr/bin/env bash
# test_herdr_outside_pane.sh — a hall that runs as a service (never inside a herdr pane) can still seat a worker
# when the herdr server answers, and it seats in the arm's workspace (2026-12-13, Bilskirnir: "no herdr session —
# cannot seat an Eindri"). A fake herdr stands in for the server: nothing is seated, only `available` runs.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
RUN="$ROOT/bin/seat/herdr-run.sh"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; no() { printf 'FAIL %s\n' "$1"; fail=1; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/state"
cat >"$T/bin/herdr" <<'EOF'
#!/usr/bin/env bash
[ "$1" = --session ] && shift 2
case "$1 ${2:-}" in
  "status --json")
    if [ "${FAKE_HERDR_UP:-1}" = 1 ]; then echo '{"server":{"running":true,"compatible":true}}'
    else echo '{"server":{"running":false}}'; fi ;;
  "workspace list")
    echo '{"result":{"workspaces":[{"label":"review","workspace_id":"wR"},{"label":"arm","workspace_id":"wA"},{"label":"halls","workspace_id":"wH"}]}}' ;;
  "pane current") exit 1 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$T/bin/herdr"
avail() { env -u HERDR_ENV -u HERDR_WORKSPACE_ID -u HERDR_PANE_ID -u HERDR_SESSION PATH="$T/bin:$PATH" HDR="$T/bin/herdr" \
  YMIR_STATE_DIR="$T/state" "$@" bash "$RUN" seat-available 2>&1; }

out="$(avail)"
printf '%s' "$out" | grep -q '"yes","outside","wA"' && ok 'outside a pane, a running server seats in the arm workspace' \
  || no "outside a pane with a running server: $out"

out="$(avail YMIR_HERDR_WORKSPACE=halls)"
printf '%s' "$out" | grep -q '"yes","outside","wH"' && ok 'the home can name the workspace (YMIR_HERDR_WORKSPACE)' \
  || no "named workspace: $out"

out="$(avail FAKE_HERDR_UP=0)"
printf '%s' "$out" | grep -q '"no","not inside herdr (HERDR_ENV unset) and no herdr server answers"' \
  && ok 'no pane and no server: refused, with the reason' || no "no server: $out"

out="$(avail YMIR_HERDR_OUTSIDE=0)"
printf '%s' "$out" | grep -q '"no",.*YMIR_HERDR_OUTSIDE=0' && ok 'YMIR_HERDR_OUTSIDE=0 keeps the in-pane-only rule' \
  || no "opt-out: $out"

# `available` (and so `run`) keeps its old meaning: outside a pane a scheduled step runs inline, never in a tab
out="$(env -u HERDR_ENV PATH="$T/bin:$PATH" HDR="$T/bin/herdr" YMIR_STATE_DIR="$T/state" bash "$RUN" available 2>&1)"
printf '%s' "$out" | grep -q '"no","not inside herdr' && ok '`available` still says no outside a pane (run stays inline)' \
  || no "available outside a pane: $out"
out="$(env -u HERDR_ENV PATH="$T/bin:$PATH" HDR="$T/bin/herdr" YMIR_STATE_DIR="$T/state" bash "$RUN" run step -- echo inline-ran 2>&1)"
[ "$out" = inline-ran ] && ok '`run` outside a pane runs the step inline' || no "run outside a pane: $out"

[ "$fail" = 0 ] && echo "test_herdr_outside_pane: PASS" || echo "test_herdr_outside_pane: FAIL"
exit "$fail"
