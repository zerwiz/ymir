#!/usr/bin/env bash
# test_bin_help_and_state.sh — the --help gate can fail, its stamp stops a script before it acts, and the
# bin index refuses a script that does not parse or has no header.
#
# FENCED: planted trees in a temp directory. No script of this house is run.
#
#   bash bin/gates/tests/test_bin_help_and_state.sh
# Exit: 0 every case holds · 1 a case failed.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { fail=1; printf '  FAIL %s\n' "$1"; [ -n "${2-}" ] && printf '       %s\n' "$(printf '%s' "$2" | tail -c 700)"; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export PYTHONDONTWRITEBYTECODE=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid

P="$T/tree"; mkdir -p "$P/.pi" "$P/RULES" "$P/bin/gates/registers" "$P/bin/records" "$P/bin/x"
cp "$ROOT/bin/gates/help-line.py" "$ROOT/bin/gates/inventory.sh" "$P/bin/gates/"
cp "$ROOT/bin/records/woven_tail.py" "$P/bin/records/"
printf '#!/usr/bin/env bash\n# act.sh — writes the marker.\nset -u\n: >"${MARK:?}"\n' >"$P/bin/x/act.sh"
printf '#!/usr/bin/env python3\n"""act.py — writes the marker."""\nfrom __future__ import annotations\nimport os\nopen(os.environ["MARK"], "w").close()\n' >"$P/bin/x/act.py"
printf '#!/usr/bin/env bash\n# pass.sh — hands its arguments on.\nexec true "$@"\n' >"$P/bin/x/pass.sh"
printf '#!/usr/bin/env bash\n# says.sh — mentions --help only in a comment.\necho "run: other --help-me"\n' >"$P/bin/x/says.sh"
printf '# a-lib.sh — sourced.\n' >"$P/bin/x/a-lib.sh"
chmod +x "$P"/bin/x/act.* "$P"/bin/x/pass.sh "$P"/bin/x/says.sh
git -C "$P" init -q; git -C "$P" add bin
help() { HELP_LINE_ROOT="$P" python3 "$P/bin/gates/help-line.py" "$@" 2>&1; }

echo "test_bin_help_and_state"
out="$(help --check)"; rc=$?
[ "$rc" = 1 ] && ok "the gate fails on a script with no --help" || bad "gate exit $rc" "$out"
for f in act.sh act.py says.sh; do case "$out" in *"no --help: bin/x/$f"*) ok "it names $f" ;; *) bad "$f not named" "$out" ;; esac; done
case "$out" in *pass.sh*|*a-lib.sh*) bad "a forwarder or a library was named" "$out" ;; *) ok "a forwarder and a library are not named" ;; esac

out="$(help --write)" && ok "--write stamps them" || bad "--write failed" "$out"
git -C "$P" add bin
help --check >/dev/null && ok "the gate passes afterwards" || bad "gate still fails" "$(help --check)"
for run in "bash $P/bin/x/act.sh --help" "bash $P/bin/x/act.sh -h" "python3 $P/bin/x/act.py --help"; do
  rm -f "$T/mark"; out="$(MARK="$T/mark" $run 2>&1)"; rc=$?
  if [ "$rc" = 0 ] && [ ! -e "$T/mark" ] && [ "$(printf '%s\n' "$out" | wc -l)" = 1 ] && case "$out" in act.*) true ;; *) false ;; esac
  then ok "one line, exit 0, nothing done: ${run##*/}"; else bad "${run##*/}: exit $rc" "$out"; fi
done
rm -f "$T/mark"; MARK="$T/mark" bash "$P/bin/x/act.sh"; [ -e "$T/mark" ] && ok "without --help it still does its work" || bad "act.sh no longer works"
rm -f "$T/mark"; MARK="$T/mark" bash -c 'f="$1"; set -- --help; . "$f"' caller "$P/bin/x/act.sh" >/dev/null; [ -e "$T/mark" ] && ok "sourced, it does not read its caller's --help" || bad "a sourced script swallowed --help"
help --write >/dev/null; [ "$(grep -c 'is answered before anything runs' "$P/bin/x/act.sh")" = 1 ] && ok "stamping twice changes nothing" || bad "stamped twice"

inv() { bash "$P/bin/gates/inventory.sh" --check 2>&1; }
out="$(inv)"; rc=$?; [ "$rc" = 0 ] && ok "the index gate passes a clean tree" || bad "clean tree: exit $rc" "$out"
printf '#!/usr/bin/env bash\n# torn.sh — does not parse.\nif then\n' >"$P/bin/x/torn.sh"
printf '#!/usr/bin/env bash\nset -u\ntrue\n' >"$P/bin/x/bare.sh"; git -C "$P" add bin
out="$(inv)"; rc=$?
[ "$rc" = 1 ] && case "$out" in *"does not parse"*bin/x/torn.sh*) true ;; *) false ;; esac && ok "it refuses a script that does not parse" || bad "torn.sh: exit $rc" "$out"
case "$out" in *bin/x/bare.sh*) ok "it refuses a script with no header" ;; *) bad "bare.sh passed" "$out" ;; esac
bash "$P/bin/gates/inventory.sh" >/dev/null 2>&1
grep -q '"torn.sh".*"broken",' "$P/bin/x/INDEX.md" && ok "the index says torn.sh is broken" || bad "state" "$(grep torn "$P/bin/x/INDEX.md")"
grep -q '"act.sh".*"stamped"$' "$P/bin/x/INDEX.md" && ok "the index says how --help is answered" || bad "help column" "$(grep act.sh "$P/bin/x/INDEX.md")"
exit "$fail"
