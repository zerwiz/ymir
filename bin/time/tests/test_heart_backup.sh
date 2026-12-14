#!/usr/bin/env bash
# test_heart_backup.sh — plan 413: off until enabled; snapshots share unchanged files; databases are copied by
# SQLite's backup; a restore is checked; old nights are pruned to days then weeks; a missed night is said.
set -uo pipefail
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
pass=0; fail=0
t() { local n=$1; shift; if "$@"; then printf '  ok   %s\n' "$n"; pass=$((pass+1)); else printf '  FAIL %s\n' "$n"; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/h" YMIR_HEART_BACKUP_CONFIG="$T/c.yaml"; mkdir -p "$HOME/work" "$HOME/app"
echo same >"$HOME/work/a"; python3 -c 'import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute("create table t(x)"); c.commit()' "$HOME/app/x.db"
B="$ROOT/bin/time/heart-backup.py"; D="$T/dest"
settings() { printf 'enabled: %s\nsource: ""\nroot: "~"\ndest: %s\npaths: [work]\nsqlite: [app/*.db]\n' "$1" "$2" >"$T/c.yaml"; }
settings false "$D"; python3 "$B" run >"$T/o" 2>&1
t "off until enabled" test ! -e "$D"
settings true "$D"
today="$(date +%F)"; yday="$(date -d yesterday +%F 2>/dev/null || date -v-1d +%F)"
python3 "$B" run >"$T/o" 2>&1; mv "$D/$today" "$D/$yday"
python3 "$B" run >"$T/o" 2>&1
t "today's snapshot holds the file" grep -qx same "$D/$today/work/a"
t "an unchanged file is a hard link, not a copy" test "$D/$today/work/a" -ef "$D/$yday/work/a"
t "the database came through SQLite's backup" test -f "$D/$today/_sqlite/app/x.db"
t "the folder is the owner's alone" test "$(python3 -c 'import os,sys;print(oct(os.stat(sys.argv[1]).st_mode)[-3:])' "$D")" = 700
t "status is quiet for a fresh night" python3 "$B" status
t "the restore is proven" bash -c 'python3 "$0" restore-test | grep -q "1 databases.0 corrupt"' "$B"
echo garbage >"$D/$today/_sqlite/app/x.db"
t "a broken database fails the restore test" bash -c '! python3 "$0" restore-test >/dev/null 2>&1' "$B"

settings true "$T/old"
for n in $(seq 0 90); do mkdir -p "$T/old/$(date -d "-$n day" +%F 2>/dev/null || date -v-"$n"d +%F)"; done
python3 "$B" prune >"$T/o"
kept="$(ls "$T/old" | wc -l | tr -d ' ')"
t "14 nights and 8 weeks are kept ($kept)" test "$kept" = 22
mkdir -p "$T/stale/2000-01-01"; settings true "$T/stale"
t "a missed night is said" bash -c '! python3 "$0" status >/dev/null 2>&1' "$B"
printf '%s ok, %s failed\n' "$pass" "$fail"; [ "$fail" = 0 ]
