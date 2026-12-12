#!/usr/bin/env bash
# test_workers_board.sh — the parallel-agents board (plan 395 item 17, /api/views/workers): every live pane and every
# open or recent errand, with its pane state, last tool, branch and PR; what is not read is "unmeasured", never 0.
# Hermetic: a temp state, a canned connector answer and herdr pane list, a temp git worktree.
# Usage: test_workers_board.sh · Exit: 0 all pass · 1 a failure.
set -u
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd -- "$HERE/../../.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$(printf '%s' "$2" | head -5)"; return 0; }
B="$ROOT/bin/agents/workers-board.py"
NOW=1797000000
echo "test_workers_board"

# a project repo with a worktree on its own branch
git init -q -b main "$T/proj" && git -C "$T/proj" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$T/proj" remote add origin https://example.invalid/acme/widget.git
git -C "$T/proj" worktree add -q -b eindri/live-one "$T/proj/.yggdrasil/live-one" 2>/dev/null
mkdir -p "$T/state" "$T/sessions"
# the agent's session file: two tool calls, the last one is the answer
printf '%s\n' '{"type":"message","content":[{"type":"toolCall","id":"c1","name":"read","arguments":{}}]}' \
              '{"type":"message","content":[{"type":"toolCall","id":"c2","name":"bash","arguments":{}}]}' > "$T/sessions/s.jsonl"

# live-one: a pane works it now, it claims a PR
cat > "$T/state/live-one.meta" <<EOF
id=live-one
harness=pi
model=local/test
window=w1:p1
worktree=$T/proj/.yggdrasil/live-one
project=$T/proj
launched=$((NOW - 600))
EOF
printf 'working: launched\nworking: opened https://github.com/acme/widget/pull/42 for review\n' > "$T/state/live-one.status"
# exited: its pane stands but the agent in it has exited
printf 'id=exited\nharness=claude\nwindow=w1:p3\nlaunched=%s\n' "$((NOW - 1800))" > "$T/state/exited.meta"
printf 'done: finished\n' > "$T/state/exited.status"
# old-done: finished three days ago — off the board at 48 h
printf 'id=old-done\nharness=claude\nworktree=%s\nlaunched=%s\n' "$T/proj/.yggdrasil/old-done" "$((NOW - 259200))" > "$T/state/old-done.meta"
printf 'done: shipped PR #7\n' > "$T/state/old-done.status"
# old-open: launched three days ago and still working — an open errand stays on the board
printf 'id=old-open\nharness=claude\nworktree=%s\nlaunched=%s\n' "$T/gone/.yggdrasil/old-open" "$((NOW - 259200))" > "$T/state/old-open.meta"
printf 'working: still at it\n' > "$T/state/old-open.status"
# recent-done: finished in the window, its worktree reaped, PR named by number
printf 'id=recent-done\nharness=claude\nworktree=%s\nproject=%s\nlaunched=%s\n' "$T/proj/.yggdrasil/recent-done" "$T/proj" "$((NOW - 3600))" > "$T/state/recent-done.meta"
printf 'done: PR #9 merged\n' > "$T/state/recent-done.status"

# the connector (/api/agents) sees the live pane and one pane no errand claims
cat > "$T/agents.json" <<EOF
[{"pane":"w1:p1","alive":true,"state":"working","harness":"pi","errand":"live-one","cwd":"$T/proj/.yggdrasil/live-one"},
 {"pane":"w1:p2","alive":true,"state":"idle","harness":"claude","errand":"","cwd":"$T/proj"},
 {"pane":"","alive":false,"state":"unseated","name":"bragi"}]
EOF
cat > "$T/panes.json" <<EOF
{"result":{"panes":[{"pane_id":"w1:p1","agent":"pi","agent_status":"working","agent_session":{"kind":"path","value":"$T/sessions/s.jsonl"}},
 {"pane_id":"w1:p2","agent":"claude","agent_status":"idle","agent_session":{"kind":"id","value":"00000000-0000-0000-0000-000000000000"}},
 {"pane_id":"w1:p3","agent":null,"agent_status":"unknown"}]}}
EOF
run() { YMIR_STATE_DIR="$T/state" YMIR_HOST=testhost YMIR_WORKERS_NOW=$NOW YMIR_WORKERS_AGENTS_JSON="$T/agents.json" \
        YMIR_WORKERS_PANES_JSON="$T/panes.json" HOME="$T" python3 "$B" "$@"; }
out="$(run --json)"
check() { printf '%s' "$out" | python3 -c "import json,sys; d=json.load(sys.stdin); w={x['id']: x for x in d['workers']}; $1" 2>&1; }

r=$(check 'assert d["view"]=="workers" and d["version"]==1 and d["machine"]=="testhost", d') && ok "one object, named and versioned" || bad "shape" "$r"
r=$(check 'x=w["live-one"]; assert (x["pane"],x["pane_state"],x["status"],x["tool"])==("w1:p1","working","working","bash"), x') \
  && ok "a live errand: its pane, its state, its last tool from the session file" || bad "live errand" "$r"
r=$(check 'x=w["live-one"]; assert x["branch"]=="eindri/live-one" and x["pr"]=={"number":42,"repo":"acme/widget","url":"https://github.com/acme/widget/pull/42"} and x["project"]=="widget", x') \
  && ok "its branch from git, its PR from its claim, its project from the origin" || bad "branch/pr/project" "$r"
r=$(check 'x=w["pane:w1:p2"]; assert x["kind"]=="pane" and x["tool"]=="unmeasured" and x["pane_state"]=="idle", x') \
  && ok "a pane no errand claims stays on the board; a session file not found is unmeasured" || bad "free pane" "$r"
r=$(check 'assert "old-done" not in w, "a finished errand older than the window must leave"; assert w["old-open"]["status"]=="working", w.get("old-open")') \
  && ok "an old finished errand leaves; an old open one stays" || bad "window" "$r"
r=$(check 'x=w["recent-done"]; assert x["worktree_exists"] is False and x["branch"] is None and x["pr"]["number"]==9 and x["project"]=="widget", x') \
  && ok "a reaped worktree: no branch claimed, the project still named, the PR by number" || bad "reaped" "$r"
r=$(check 'x=w["old-open"]; assert x["project"]=="unmeasured" and x["pane"] is None, x') \
  && ok "a project that cannot be read is unmeasured, never guessed" || bad "unmeasured project" "$r"
r=$(check 'assert "bragi" not in json.dumps(d["workers"]), "an unseated roster figure is not a worker"') && ok "roster figures with no pane are not workers" || bad "roster"
r=$(check 'x=w["exited"]; assert x["pane"]=="w1:p3" and x["pane_state"]=="shell" and x["tool"] is None, x') \
  && ok "a pane whose agent exited reads shell, with no tool claimed" || bad "exited" "$r"
r=$(check 'c=d["counts"]; assert (c["live_panes"],c["working"],c["open_errands"],c["with_pr"])==(2,1,2,2), c') && ok "the counts add up" || bad "counts" "$r"
r=$(check 'g={(x["machine"],x["project"]) for x in d["groups"]}; assert ("testhost","widget") in g and ("testhost","unmeasured") in g, g') \
  && ok "grouped by machine and project" || bad "groups" "$r"
# no herdr answer: tools are unmeasured, the errands are still there
out="$(YMIR_STATE_DIR="$T/state" YMIR_HOST=testhost YMIR_WORKERS_NOW=$NOW YMIR_WORKERS_AGENTS_JSON="$T/agents.json" \
       YMIR_WORKERS_PANES_JSON="$T/missing.json" HOME="$T" python3 "$B")"
r=$(check 'assert d["sources"]["herdr"]=="no answer" and w["live-one"]["tool"]=="unmeasured" and "recent-done" in w, d["sources"]') \
  && ok "no herdr answer: the tool is unmeasured, the board still stands" || bad "no herdr" "$r"
python3 "$B" --help | grep -q "parallel-agents board" && ok "--help answers before anything runs" || bad "--help"
run --toon | grep -q '^workers\[' && ok "--toon prints one row per worker" || bad "--toon"

printf 'test_workers_board: %s passed, %s failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
