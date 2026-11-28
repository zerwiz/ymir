#!/usr/bin/env bash
# test_claim_check.sh — a claimed commit or pull request is checked on the artifact before it is passed on (plan 387).
# Throwaway repositories, a fake `gh` and a fake arm door; nothing real is touched or asked.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CHECK="$ROOT/bin/agents/claim_check.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" YMIR_HOME="$T/home"; mkdir -p "$HOME/hodd/data"
unset HERDR_PANE_ID YMIR_OFFLINE YMIR_CLAIM_REPOS YMIR_MSG_FROM
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n     %s\n' "$1" "${2-}"; fail=1; }
g() { git -c user.name=t -c user.email=t@example.invalid -c init.defaultBranch=main "$@" >/dev/null 2>&1; }
g init --bare "$T/origin.git"; g clone "$T/origin.git" "$T/work"
g -C "$T/work" commit --allow-empty -m one; g -C "$T/work" push origin HEAD:main
pushed="$(git -C "$T/work" rev-parse --short=10 HEAD)"
g -C "$T/work" commit --allow-empty -m two
local_only="$(git -C "$T/work" rev-parse --short=10 HEAD)"
absent=fc8ddaa0b1
printf '#!/usr/bin/env bash\ncase "$3" in 7) echo OPEN ;; 8) echo "GraphQL: Could not resolve to a PullRequest" >&2; exit 1 ;; *) exit 1 ;; esac\n' > "$T/gh"
chmod +x "$T/gh"; export YMIR_CLAIM_GH="$T/gh" YMIR_CLAIM_REPOS="$T/work"
run() { python3 -I "$CHECK" "$@" 2>&1; }

out="$(run check "committed and pushed ($pushed)")"; rc=$?
[ "$rc" = 0 ] && grep -q "\"$pushed\",\"on-remote\"" <<<"$out" && ok "a pushed commit is borne out" || bad "pushed" "$rc $out"
out="$(run check "committed and pushed ($absent)")"; rc=$?
[ "$rc" = 1 ] && grep -q "\"$absent\",\"not-found\"" <<<"$out" && ok "a commit that does not exist is caught" || bad "absent" "$rc $out"
out="$(run check "pushed $local_only.")"; rc=$?
[ "$rc" = 1 ] && grep -q "\"$local_only\",\"local-only\"" <<<"$out" && ok "a commit that never left the machine is caught" || bad "local" "$rc $out"
out="$(YMIR_OFFLINE=1 run check "pushed $absent")"; rc=$?
[ "$rc" = 3 ] && grep -q '"unchecked"' <<<"$out" && ok "with no remote asked, a claim is unchecked, never passed or failed" || bad "offline" "$rc $out"
out="$(run check "done: https://github.com/o/r/pull/7 and https://github.com/o/r/pull/8 and https://github.com/o/r/pull/9")"; rc=$?
{ grep -q '"o/r#7","open"' <<<"$out" && grep -q '"o/r#8","not-found"' <<<"$out" && grep -q '"o/r#9","unchecked"' <<<"$out" && [ "$rc" = 1 ]; } \
  && ok "pull requests are open, absent or unchecked as GitHub says" || bad "pr" "$rc $out"
out="$(run note "I read the file at releases/53c10b701f22 and id 6d57a901-6f90-4fce; it was committed nowhere new, see deadbeef")"
[ -z "$out" ] && ok "a path, an id and a hex word are not commits" || bad "false positive" "$out"
out="$(run note "the hash $absent is odd")"
[ -z "$out" ] && ok "a line that claims nothing landed is left alone" || bad "no claim word" "$out"
out="$(run note "pushed $absent")"
case "$out" in "[claims checked"*"$absent NOT FOUND"*"]") ok "the note names the false commit";; *) bad "note" "$out";; esac
inner="${out#\[}"; inner="${inner%\]}"; case "$inner" in *[][]*) bad "the note nests a square bracket" "$out";; *) ok "the note holds no inner square bracket";; esac

# the two roads that pass a claim on: the reply door and the fleet send
printf '{"hosts":{}}' > "$HOME/hodd/data/fleet.json"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s"\n' "$T/arm.log" > "$T/arm"; chmod +x "$T/arm"
ME="$(hostname -s 2>/dev/null || uname -n)"
YMIR_REPLY_ARM="$T/arm" YMIR_REPLY_STATE="$T/replies" YMIR_REPLY_PANE='' YMIR_REPLY_ORIGIN="agent B · $ME" \
  bash "$ROOT/bin/agents/reply.sh" --to "agent A · arm $ME · $ME" "committed and pushed ($absent)" >"$T/reply.out" 2>&1
grep -q "$absent NOT FOUND" "$T/arm.log" 2>/dev/null && ok "a reply carries the verdict to its sender" || bad "reply door" "$(cat "$T/reply.out" "$T/arm.log" 2>/dev/null)"
grep -q 'claim_check.py" note' "$ROOT/bin/fleet/arm-send.sh" && grep -qF '$text${checked:+ $checked}' "$ROOT/bin/fleet/arm-send.sh" \
  && ok "the fleet send appends the verdict before it hands the line" || bad "arm-send wiring"
exit "$fail"
