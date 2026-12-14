#!/usr/bin/env bash
# test_home_sync_clock.sh — the clock commits the records the house writes itself, and holds on anything else.
# Runs against a throwaway home and a throwaway remote; never touches the real home.
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
PASS=0; FAIL=0
check() { if [ "$1" = "0" ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); printf 'FAIL: %s\n' "$2"; fi; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
git init -q --bare -b main "$T/remote.git"
git clone -q "$T/remote.git" "$T/home" 2>/dev/null
cd "$T/home" || exit 1
mkdir -p hodd/memory/comms
echo a >hodd/memory/runes_audit.md; echo '{}' >hodd/memory/comms/telegram.jsonl; echo x >notes.md
git add . && git -c user.name=t -c user.email=t@t commit -qm init && git push -q origin main
# the state dir is fenced outside the planted home: a real home ignores state/* (its .gitignore), this one has none,
# and the clock's GitHub reach stamp (bin/forge/github-reach-lib.sh) lives in state
clock() { YMIR_HOME="$T/home" YMIR_STATE_DIR="$T/state" bash "$ROOT/bin/vault/home-sync-clock.sh" >/dev/null 2>&1; }
# 1. a dirty runes ledger and a dirty comms log are committed and pushed (2026-11-13: the comms log held the clock)
echo b >>hodd/memory/runes_audit.md; echo '{"m":1}' >>hodd/memory/comms/telegram.jsonl
clock; check $? "records committed and pushed"
[ -z "$(git status --porcelain)" ]; check $? "tree clean after the clock"
[ "$(git rev-list --count origin/main..HEAD)" = 0 ]; check $? "nothing left unpushed"
# 1b. the heart, 2026-12-12: 16 dirty files held the clock for days, and every one was a record the house writes
#     itself — machine inventories, the name and service registers, the mail logs, the errand briefs. They are
#     committed and pushed by name, a NEW errand's brief too; a stray env file beside them is never swept up.
mkdir -p hodd/machines/host-a hodd/identity hodd/memory/mail hodd/data/pr-x-review hodd/data/new-errand config
for f in hodd/machines/host-a/running.yaml hodd/identity/names.yaml hodd/identity/services.yaml hodd/memory/mail/messages.jsonl hodd/data/pr-x-review/brief.md; do echo v1 >"$f"; done
git config filter.gna-redact.clean cat
git add hodd && git -c user.name=t -c user.email=t@t commit -qm records && git push -q origin main
for f in hodd/machines/host-a/running.yaml hodd/identity/names.yaml hodd/identity/services.yaml hodd/memory/mail/messages.jsonl hodd/data/pr-x-review/brief.md; do echo v2 >>"$f"; done
echo brief >hodd/data/new-errand/brief.md; echo SECRET=1 >config/stray.env
clock; check $? "the house's own records are committed and pushed"
[ -z "$(git status --porcelain | grep -v '^??')" ]; check $? "no tracked record is left dirty"
git ls-files --error-unmatch hodd/data/new-errand/brief.md >/dev/null 2>&1; check $? "a new errand's brief is committed"
! git ls-files --error-unmatch config/stray.env >/dev/null 2>&1; check $? "a stray env file is never swept up"
[ "$(git rev-list --count origin/main..HEAD)" = 0 ]; check $? "nothing left unpushed"
rm -f config/stray.env
# 2. any other dirty file holds the clock, and nothing is committed
echo y >>notes.md; echo c >>hodd/memory/runes_audit.md
before=$(git rev-parse HEAD)
clock; [ $? = 3 ]; check $? "a scratch file holds the clock (exit 3)"
[ "$(git rev-parse HEAD)" = "$before" ]; check $? "nothing committed when held"
# 3. 2026-12-14: a record written WHILE the pass runs (after its commit) is the next pass's, never a hold
git checkout -q -- notes.md; clock
mkdir -p "$T/bin"; REAL_GIT="$(command -v git)"
cat >"$T/bin/git" <<STUB
#!/usr/bin/env bash
case " \$* " in *" fetch "*) echo late >>"$T/home/hodd/memory/runes_audit.md" ;; esac
exec "$REAL_GIT" "\$@"
STUB
chmod +x "$T/bin/git"
echo d >>hodd/memory/runes_audit.md
PATH="$T/bin:$PATH" clock; check $? "a record written during the pass does not hold the clock"
[ "$(git rev-list --count origin/main..HEAD)" = 0 ]; check $? "the earlier records were pushed"
grep -q late hodd/memory/runes_audit.md; check $? "the late record was written (the test is real)"
printf 'test_home_sync_clock: %s passed, %s failed\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
