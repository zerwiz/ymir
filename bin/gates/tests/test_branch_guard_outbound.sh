#!/usr/bin/env bash
# test_branch_guard_outbound.sh — plan 440 item 2: branch-guard judges what a push SENDS:
# a keystore/*.jks/keystore.properties asset, a personal commit mailbox, and the home's deny list.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
BG="$ROOT/bin/gates/guards/branch-guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n' "$1"; }

H="$T/home"; mkdir -p "$H/hodd/security"
WORD="Qux""mire"; printf '%s\n' "$WORD" >"$H/hodd/security/operator-words.txt"
R="$T/repo"; git init -q -b main "$R"
git -C "$R" config user.name tester; git -C "$R" config user.email "1+tester@users.noreply.github.com"
printf 'seed\n' >"$R/README.md"; git -C "$R" add README.md; git -C "$R" commit -qm seed --no-verify
git -C "$R" update-ref refs/remotes/origin/main HEAD
export YMIR_HOME="$H"

new_branch() { git -C "$R" checkout -q -B "$1" origin/main; }
commit_all() {  # <msg> [git commit extra...]
  local msg="$1"; shift
  git -C "$R" add -A >/dev/null
  git -C "$R" -c user.name=tester -c user.email=1+tester@users.noreply.github.com commit -qm "$msg" --no-verify "$@"
}

new_branch work
printf 'ok\n' >"$R/note.txt"; commit_all clean
out="$(bash "$BG" --repo "$R" --range origin/main HEAD 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "a clean range passes outbound" || bad "clean range rc=$rc: $out"

new_branch keystore
printf 'storePassword=abc\n' >"$R/keystore.properties"; commit_all k
out="$(bash "$BG" --repo "$R" --range origin/main HEAD 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "keystore.properties is refused" || bad "keystore.properties rc=$rc: $out"
case "$out" in *storePassword*) bad "the refusal printed the password value" ;; *) ok "the refusal prints no value" ;; esac

new_branch jks
printf 'binary-ish\n' >"$R/release.jks"; commit_all k
out="$(bash "$BG" --repo "$R" --range origin/main HEAD 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a .jks asset is refused" || bad ".jks rc=$rc: $out"

new_branch content
printf 'android {\n  signingConfigs {\n    release {\n      storePassword = "hunter2hunter2"\n    }\n  }\n}\n' >"$R/build.gradle"
commit_all k
out="$(bash "$BG" --repo "$R" --range origin/main HEAD 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a keystore password line in the diff is refused" || bad "keystore content rc=$rc: $out"

new_branch mailbox
printf 'mailbox\n' >"$R/m.txt"
git -C "$R" add m.txt
git -C "$R" -c user.name=tester -c user.email="dev@example.org" commit -qm m --no-verify
out="$(bash "$BG" --repo "$R" --range origin/main HEAD 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a personal commit mailbox is refused" || bad "mailbox rc=$rc: $out"

new_branch denied
printf 'a note naming %s\n' "$WORD" >"$R/notes.txt"; commit_all w
out="$(bash "$BG" --repo "$R" --range origin/main HEAD 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "a word on the home deny list is refused" || bad "deny list rc=$rc: $out"

# hook mode: refs on stdin, remote tip zero, origin/main present
new_branch hook
printf 'storePassword = x\n' >"$R/keystore.properties"; commit_all h
out="$(printf '%s %s %s %s\n' refs/heads/hook "$(git -C "$R" rev-parse HEAD)" refs/heads/hook 0000000000000000000000000000000000000000 | bash "$BG" --repo "$R" 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok "hook mode refuses an outbound keystore" || bad "hook mode rc=$rc: $out"

printf 'test_branch_guard_outbound: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
