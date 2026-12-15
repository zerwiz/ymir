#!/usr/bin/env bash
# backup.sh is honest: it writes the snapshot on the state shelf and never stages or commits anything
# in the home (plan 442, P-0197). An older caller's --commit/--push says so plainly.
set -uo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
h="$t/home"; mkdir -p "$h/state/assistant" "$h/hodd"
export YMIR_HOME="$h"; unset YMIR_HOARD YMIR_STATE_DIR
git -C "$h" init -q; git -C "$h" config user.email t@t; git -C "$h" config user.name t
git -C "$h" config core.hooksPath .git/hooks
printf 'base\n' > "$h/base"; git -C "$h" add base; git -C "$h" commit -qm base
printf '{"q":1}\n' > "$h/state/assistant/digest.jsonl"
printf 'in flight\n' > "$h/other"; git -C "$h" add other
run() { bash "$root/systems/skirnir/services/backup.sh" --push 2>&1; }
die() { echo "FAIL: $1"; printf '%s\n' "${out:-}"; exit 1; }

before="$(git -C "$h" ls-files -s)"
out="$(run)"; rc=$?
[ "$rc" -eq 0 ] || die "backup exited $rc"
case "$out" in *"state/saves/assistant/"*) ;; *) die "the snapshot did not land on the state shelf" ;; esac
case "$out" in *"nothing to commit"*) ;; *) die "the state shelf was not said to be outside the home" ;; esac
[ "$(git -C "$h" ls-files -s)" = "$before" ] || die "the index changed: $(git -C "$h" diff --cached --name-only)"
[ "$(git -C "$h" rev-list --count HEAD)" = 1 ] || die "a commit was made in the home"
[ ! -e "$h/hodd/saves/assistant" ] || die "a snapshot was written under hodd/saves/assistant"
[ -f "$(find "$h/state/saves/assistant" -name digest.jsonl | head -1)" ] || die "the snapshot file is missing"
[ "$(git -C "$h" diff --cached --name-only)" = other ] || die "the other job's staged file moved"
echo "PASS backup.sh writes only the state shelf and never touches the home index or history"
