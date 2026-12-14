#!/usr/bin/env bash
# test_reaper_spares_live_workers.sh — the house never closes its own live workers (2026-12-14, problem P-0034).
#
# The fault: a worker's pane read `idle` for one sample (right after seating, between turns, while it waited on a
# background task). The arm's handoff sweep filed a stub "finished without a terminal word" on the report shelf,
# seat-audit.sh counted that stub as the worker's report (`recon-with-report`), and seat-reap.sh closed the tab.
#
# Fenced: a planted repository, a temp state shelf, a stubbed herdr and gh. Nothing real is read or written.
#
#   handoff · a just-seated idle worker gets no stub on the first sweep (the grace starts)
#   handoff · a working sample resets the grace
#   handoff · idle past the grace: the stub is filed, marked `stub:`, and the wake says the seat is left open
#   audit   · a worker with only the stub is never closable (the stub is not a report)
#   audit   · a worker whose errand record reads `working` is never closable, report or not
#   audit   · a harness that spoke inside the grace, with no errand record, rests
#   audit   · a worker that acclaimed done, with its own report, is still closable
#   reap    · the reaper closes the finished one and only that one
set -u
# hermetic: a seat's own home and state must not leak in (the helm state would resolve to the live one)
unset YMIR_HOME BROKK_HOME BROKK_ROOT_OVERRIDE BROKK_STATE_OVERRIDE BROKK_CONFIG_OVERRIDE
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export YMIR_HOME="$T/ymirhome"; unset YMIR_STATE_DIR
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fail=0
ok()  { printf 'ok    %s\n' "$1"; }
bad() { printf 'FAIL  %s\n' "$1"; fail=1; }

# ── the planted repository: four recon seats (no commit of their own) ─────────
R="$T/repo"; W="$R/.yggdrasil"; S="$T/state"
git init -q --bare "$T/remote.git"
git init -q -b main "$R"
git -C "$R" remote add origin "https://github.com/planted/repo.git"
git -C "$R" remote add local "$T/remote.git"
mkdir -p "$R/.pi" "$R/RULES" "$W" "$S/eindri-reports" "$T/bin" "$T/fx"
: >"$R/.pi/x"; : >"$R/RULES/x"
git -C "$R" add -A && git -C "$R" commit -qm base
git -C "$R" push -q local main
git -C "$R" fetch -q local && git -C "$R" update-ref refs/remotes/origin/main refs/remotes/local/main
for n in fresh silent talking doneit; do git -C "$R" worktree add -q -b "eindri/$n" "$W/$n" main; done

cat >"$T/bin/herdr" <<'STUB'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "agent list") cat "${STUB_DIR:?}/agents.json" ;;
  *) echo "$*" >>"${STUB_DIR:?}/closed"; exit 0 ;;
esac
STUB
printf '#!/usr/bin/env bash\necho "[]"\n' >"$T/bin/gh"
chmod +x "$T/bin/herdr" "$T/bin/gh"
: >"$T/fx/session-talking.jsonl"            # the harness of `talking` spoke just now
cat >"$T/fx/agents.json" <<JSON
{"result":{"agents":[
 {"agent":"claude","agent_status":"idle","pane_id":"w9:p1","tab_id":"w9:t1","workspace_id":"w9","focused":false,"cwd":"$W/fresh","foreground_cwd":"$W/fresh"},
 {"agent":"claude","agent_status":"idle","pane_id":"w9:p2","tab_id":"w9:t2","workspace_id":"w9","focused":false,"cwd":"$W/silent","foreground_cwd":"$W/silent"},
 {"agent":"claude","agent_status":"idle","pane_id":"w9:p3","tab_id":"w9:t3","workspace_id":"w9","focused":false,"cwd":"$W/talking","foreground_cwd":"$W/talking",
  "agent_session":{"kind":"path","value":"$T/fx/session-talking.jsonl"}},
 {"agent":"claude","agent_status":"idle","pane_id":"w9:p4","tab_id":"w9:t4","workspace_id":"w9","focused":false,"cwd":"$W/doneit","foreground_cwd":"$W/doneit"}
]}}
JSON
export STUB_DIR="$T/fx"

# ── 1. the handoff sweep: one idle sample is not a finish ─────────────────────
mkdir -p "$T/tree/bin/agents" "$T/tree/bin/vault"
cp "$root/bin/agents/eindri-handoff.sh" "$root/bin/agents/eindri-wake-lib.sh" "$T/tree/bin/agents/"
cp "$root/bin/vault/hoard-lib.sh" "$T/tree/bin/vault/"
printf 'id=fresh\nworktree=%s\nwindow=w9:p1\nmode=build\nseat_state=working\n' "$W/fresh" >"$S/fresh.meta"
printf 'working: launched\n' >"$S/fresh.status"
handoff() { env PATH="$T/bin:$PATH" YMIR_STATE_DIR="$S" BROKK_STATE_OVERRIDE="$S" EINDRI_SLOW_SWEEP_SECONDS=999999 "$@" \
              bash "$T/tree/bin/agents/eindri-handoff.sh" sweep >/dev/null 2>&1; }
helm_state() { env YMIR_STATE_DIR="$S" bash -c '. "$1/bin/vault/hoard-lib.sh"; . "$1/bin/agents/eindri-wake-lib.sh"; eindri_helm_state X "$2"; printf %s "$X"' _ "$T/tree" "$S"; }
H="$(helm_state)"; [ -n "$H" ] || H="$S"

handoff
[ -f "$H/eindri-reports/fresh.md" ] && bad "a just-seated idle worker got a stub on the first sweep" \
                                     || ok "a just-seated idle worker gets no stub on the first sweep"
[ -f "$H/.handoff-idle/fresh" ] && ok "the first idle sample starts the grace" || bad "no idle stamp was written"
grep -q '^seat_state=working$' "$S/fresh.meta" && ok "the seat is not marked done" || bad "the seat was marked done"

sed -i 's/"agent_status":"idle","pane_id":"w9:p1"/"agent_status":"working","pane_id":"w9:p1"/' "$T/fx/agents.json"
handoff
[ -f "$H/.handoff-idle/fresh" ] && bad "a working sample left the grace running" || ok "a working sample resets the grace"
sed -i 's/"agent_status":"working","pane_id":"w9:p1"/"agent_status":"idle","pane_id":"w9:p1"/' "$T/fx/agents.json"

# idle for hours, the record quiet for hours: the stub is filed and the helm is woken
mkdir -p "$H/.handoff-idle"; echo $(( $(date +%s) - 7200 )) >"$H/.handoff-idle/fresh"
touch -d '3 hours ago' "$S/fresh.status" "$S/fresh.meta"  # the seat itself is older than its idle stamp (a stamp older than the meta is reset)
handoff
if [ -f "$H/eindri-reports/fresh.md" ]; then
  ok "idle past the grace: the stub is filed"
  grep -q '^swept: ' "$H/eindri-reports/fresh.md" && ok "the stub carries the swept: mark" || bad "the stub is unmarked"
else
  bad "idle past the grace: no stub was filed"
fi
grep -rqs 'fresh went silent' "$H"/.wake-queue* && ok "the helm is woken: the worker went silent, the seat is left open" \
                                                 || bad "no 'went silent' wake reached the helm"

# ── 2. the audit: stubs, open errands and the grace ──────────────────────────
cp "$H/eindri-reports/fresh.md" "$S/eindri-reports/fresh.md" 2>/dev/null
[ -f "$S/eindri-reports/fresh.md" ] || printf '# fresh — finished without a terminal word\n\nswept: eindri-handoff sweep\n' >"$S/eindri-reports/fresh.md"
printf '# silent\n\nhalf the findings\n' >"$S/eindri-reports/silent.md"
printf 'working: launched\n' >"$S/silent.status"
printf '# talking\n\nsome findings\n' >"$S/eindri-reports/talking.md"
printf '# doneit\n\nthe findings\n' >"$S/eindri-reports/doneit.md"
printf 'working: launched\ndone: the findings are filed\n' >"$S/doneit.status"

audit="$(env PATH="$T/bin:$PATH" BROKK_ROOT_OVERRIDE="$R" BROKK_HOME="$R" BROKK_STATE_OVERRIDE="$S" HERDR_PANE_ID=none \
          bash "$root/bin/seat/seat-audit.sh" --tsv 2>&1)"
verdict() { printf '%s\n' "$audit" | awk -F'\t' -v p="$1" '$1==p{print $14}'; }
v="$(verdict w9:p1)"; case "$v" in landed|recon-with-report) bad "the stub-only worker reads $v" ;; *) ok "the stub-only worker is not closable ($v)" ;; esac
v="$(verdict w9:p2)"; [ "$v" = errand-open ] && ok "an errand that reads working is never closable ($v)" || bad "the working errand reads $v"
v="$(verdict w9:p3)"; [ "$v" = resting ] && ok "a harness that spoke inside the grace rests ($v)" || bad "the talking seat reads $v"
v="$(verdict w9:p4)"; [ "$v" = recon-with-report ] && ok "a worker that acclaimed done is still closable ($v)" || bad "the done seat reads $v"

# ── 3. the reaper acts on that and nothing else ──────────────────────────────
: >"$T/fx/closed"
env PATH="$T/bin:$PATH" BROKK_ROOT_OVERRIDE="$R" BROKK_HOME="$R" BROKK_STATE_OVERRIDE="$S" HERDR_PANE_ID=none \
    SEAT_REAP_REPORT="$T/reap.md" HOME="$T/home" bash "$root/bin/seat/seat-reap.sh" --sweep >/dev/null 2>&1
grep -q 'w9:t4' "$T/fx/closed" && ok "the finished worker's tab is closed" || bad "the finished worker's tab was not closed"
grep -qE 'w9:(t|p)[123]' "$T/fx/closed" && bad "a live worker was closed: $(tr '\n' ' ' <"$T/fx/closed")" \
                                       || ok "no live worker was closed"
exit "$fail"
