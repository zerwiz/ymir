#!/usr/bin/env bash
# test_alarm_tiers.sh — plan 430: only real trouble wakes the helm; the rest waits for the digest.
# Fenced: a temp home, a stand-in arm door, stand-in notifiers, a loopback Telegram that answers nobody.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
DOOR="$ROOT/bin/notify/send.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass+1)); }
bad() { printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '        %s\n' "$2"; fail=$((fail+1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "wanted $3, got $2"; fi; }

mkdir -p "$T/shim" "$T/home/state" "$T/home/config" "$T/home/hodd/data"
for n in notify-send omarchy-notification-send systemd-run; do printf '#!/bin/sh\nexit 0\n' >"$T/shim/$n"; done
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s/arm"\n' "$T" >"$T/shim/arm-send"
chmod +x "$T/shim/"*
export PATH="$T/shim:$PATH" YMIR_HOME="$T/home" HOME="$T/home" YMIR_NOTIFY_HOST=testhost YMIR_NOTIFY_VAULT=0
export YMIR_NOTIFY_ARM_SEND="$T/shim/arm-send" YMIR_NOTIFY_HOUR=12 YMIR_NOTIFY_FLUSH_SCHEDULE=0
export TELEGRAM_API_BASE=http://127.0.0.1:1 TELEGRAM_BOT_TOKEN=x TELEGRAM_OWNER_ID=1
unset YMIR_STATE_DIR BROKK_STATE_OVERRIDE YMIR_ALARM_TIERS 2>/dev/null || true

tier_of() { timeout 90 bash "$DOOR" "$@" 2>&1 | awk '/^tier\[1\]/{getline; split($0,a,"\""); print a[2]}'; }
woke() { cat "$T/arm" "$T/home/state/.wake-queue" 2>/dev/null | grep -cF -- "$1"; }

# ── the page list ──
page() { local name="$1"; shift; is "pages: $name" "$(tier_of "$@")" page; }
page "a Garmr CRITICAL"            --source garmr --severity CRITICAL --message "CRITICAL: x changed /etc/sudoers" --key "garmr:a:x:/etc/sudoers"
page "a disk under 25 GB"          --source ward --severity HIGH --message "disk / has 3 GiB free" --key "disk_low:/"
page "a disk filling in two hours" --source ward --severity HIGH --message "box-watch h: / will be full" --key "box-watch:h:disk-full-soon:/"
page "sustained heat"              --source ward --severity HIGH --message "box-watch h: CPU at 95 C" --key "box-watch:h:heat:cpu"
page "a service down five minutes" --source ward --severity HIGH --message "the well bridge is down" --key "down:well"
page "every worker at its limit"   --source ward --severity HIGH --message "every claude agent is stopped" --key "usage-limit:claude"
page "deleted home files"          --source ward --severity HIGH --message "3 tracked files deleted" --key "home-deleted"
page "a corrupt queue"             --source ward --severity HIGH --message "NUL bytes in .wake-queue" --key "corrupt:.wake-queue"
page "a failing sign-in door"      --source ward --severity HIGH --message "cannot read users" --key "signin-door:users"
page "a wedged review seat"        --source ward --severity HIGH --message "review seat pr-1-review is wedged" --key "review-seat:pr-1"
page "a failed release build"      --source engine --severity HIGH --message "a release build failed during the update" --key "release-failed:apps"
page "a blind judge"               --source garmr --severity HIGH --message "the judge is blind" --key "garmr:judge-blind"
page "a stale candidate marker (the line runtime-candidate.sh sends)" --source runtime-candidate --severity HIGH --message "stale candidate marker on h: older than 2 hours — clear it: bin/engine/runtime-candidate.sh clear" --key runtime-candidate-stale
page "a machine silent on the candidate (candidate-follow.sh watch)" --source runtime-candidate --severity HIGH --message "h has not answered the candidate c in 61 minutes" --key "runtime-candidate-silent:h:c"
page "a failed candidate fold" --source runtime-candidate --severity HIGH --message "folding the finished branches into the next candidate failed" --key runtime-candidate-fold
page "a scheduled job's first failure" --source cron --severity HIGH --message "job failed (rc=1): bin/x.sh" --key "cron-fail:x:2026-01-01"

# ── the noise list ──
quiet() { local name="$1"; shift; is "waits: $name" "$(tier_of "$@")" digest; }
quiet "Garmr HIGH with no file"   --source garmr --severity HIGH --message "HIGH: chmod matched the identity watch" --key "garmr:b:chmod:"
quiet "idle burn"                 --source ward --severity HIGH --message "box-watch h: idle-burn: x" --key "box-watch:h:idle-burn:unit:x"
quiet "load"                      --source ward --severity HIGH --message "box-watch h: load 40 on 16 CPUs" --key "box-watch:h:load"
quiet "desk lost a hand"          --source ward --severity CRITICAL --message "the desk on h: lost 1 hand" --key "desk:1"
quiet "a review verdict"          --source review --severity HIGH --message "review verdict on PR #1: REFUSE — the merge failed" --key "review:pr-1.a"
quiet "contracts red after a flip" --source cron --severity HIGH --message "job failed (rc=1): contracts.sh check" --key "cron-fail:c:2026-01-01"
is "off: the hourly-collapse line" "$(tier_of --source engine --severity HIGH --message "more than 8 engine events this hour" --key "pr-watch:9")" off

# ── what a tier does ──
is "a digest line wakes nobody"    "$(woke 'load 40 on 16 CPUs')" 0
is "an off line wakes nobody"      "$(woke 'more than 8 engine events')" 0
[ "$(woke 'the well bridge is down')" -ge 1 ] && ok "a page reaches the arm" || bad "a page reaches the arm"
grep -q '"tier": "digest".*load 40 on 16 CPUs' "$T/home/state/alarms/"digest-*.jsonl && ok "the digest ledger keeps the quiet line" || bad "no digest row"

timeout 90 bash "$DOOR" --source cron --severity HIGH --message "job failed (rc=1): bin/x.sh again" --key "cron-fail:x:2026-01-02" >"$T/out" 2>&1
grep -q '"duplicate"' "$T/out" && ok "a job's repeat is not said again" || bad "cron repeat" "$(head -2 "$T/out")"

for i in 1 2 3 4 5 6 7 8 9 10; do timeout 90 bash "$DOOR" --source flood --severity HIGH --tier page --message "flood item $i end" --key "f:$i" >"$T/out" 2>&1; done
is "the tenth page in an hour waits in the digest" "$(awk '/^tier\[1\]/{getline; split($0,a,"\""); print a[2]}' "$T/out")" digest
grep -q 'flood item 10 end' "$T/home/state/alarms/"digest-*.jsonl && ok "with its own words, not a count" || bad "words lost"
! grep -rq 'more than 8 flood' "$T/home/state" && ok "no 'more than N events' line is made" || bad "collapse line made"

# ── one table, and a machine's own rules first ──
printf 'default: digest\nrules:\n  - {name: all, tier: page, source: ".*"}\nmachines:\n  testhost:\n    rules:\n      - {name: mine, tier: off, source: "^ward$"}\n' >"$T/home/config/alarm-tiers.yaml"
is "the home's table is the table"     "$(tier_of --source engine --severity INFO --message a --key t1)" page
is "a machine's own rule comes first"  "$(tier_of --source ward --severity HIGH --message b --key t2)" off
printf 'rules: [broken\n' >"$T/home/config/alarm-tiers.yaml"
is "a broken table never silences HIGH" "$(tier_of --source ward --severity HIGH --message c --key t3)" page
rm "$T/home/config/alarm-tiers.yaml"

# ── the digest: one report, one wake ──
: >"$T/arm"
out="$(DIGEST_DU_PATHS="$T/shim" DIGEST_REPO="$T" DIGEST_DECISIONS=true timeout 200 bash "$ROOT/bin/notify/digest.sh" 2>&1)"
report="$(ls "$T/home/state/alarms/"digest-*.md 2>/dev/null | head -1)"
[ -n "$report" ] && ok "the digest is written" || bad "no report" "$out"
for h in 'Alarms, by kind' 'CPU and RAM by unit' 'Disk growth' 'Governor' 'Quiet errands' 'Merges and pushes' 'Decisions waiting' 'Token spend'; do
  grep -q "## $h" "$report" 2>/dev/null && ok "it has: $h" || bad "missing section $h"
done
is "it wakes the helm once" "$(grep -c 'alarm digest' "$T/home/state/.wake-queue")" 1
timeout 60 bash "$ROOT/bin/notify/digest.sh" count | grep -q '^alarms{' && ok "count prints the night's totals" || bad "no count"

# ── the silent faults ──
git -C "$T/home" init -q; : >"$T/home/kept"; git -C "$T/home" add kept; rm "$T/home/kept"
printf 'a\0b\n' >"$T/home/state/.wake-queue"
q="$(QUIET_HERDR=/bin/false QUIET_DISK_FREE_GIB=3 python3 "$ROOT/bin/ward/house_quiet.py" --home "$T/home" 2>&1)"
case "$q" in *$'disk_low:/\t'*) ok "a disk under 25 GB is found, with what to reclaim" ;; *) bad "disk_low" "$q" ;; esac
case "$q" in *home-deleted*) ok "a deleted tracked file is found" ;; *) bad "home-deleted" "$q" ;; esac
case "$q" in *corrupt:.wake-queue*) ok "NUL bytes in the queue are found" ;; *) bad "corrupt" "$q" ;; esac
q="$(QUIET_HERDR=/bin/false QUIET_DISK_FREE_GIB=3 python3 "$ROOT/bin/ward/house_quiet.py" --home "$T/home" 2>&1)"
case "$q" in *disk_low*) bad "the disk is said once a day" "$q" ;; *) ok "the disk is said once a day" ;; esac

# ── Garmr: one group per program and target, a program's name not '?' ──
python3 - "$ROOT" <<'PY' && ok "Garmr keys without the pid and names the program" || bad "garmr key"
import sys
sys.path.insert(0, sys.argv[1] + "/bin/ward/garmr")
import brain, rules
a = {"kind": "file_change", "class": "identity", "comm": "?", "exe": "/usr/bin/chmod", "pid": "1", "target": ""}
b = dict(a, pid="2")
va, vb = rules.evaluate(a, {}), rules.evaluate(b, {})
assert brain.alert_key(va, a) == brain.alert_key(vb, b)
assert "chmod (pid 1" in va["line"]
assert rules.evaluate({"kind": "sensitive_open", "comm": "git", "target": ""}, {})["severity"] == "HIGH"
PY

printf 'alarm-tiers: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
