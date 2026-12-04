#!/usr/bin/env bash
# test_permissions.sh — one permissions file, one reader, safe defaults, and the review spawn reads it (plan 394).
# A throwaway home; nothing real is read or written.
set -u
ROOT="$(CDPATH='' command cd -- "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
P="$ROOT/bin/records/permissions.sh"
export PYTHONUSERBASE="${PYTHONUSERBASE:-$(python3 -m site --user-base)}"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/user" YMIR_HOME="$T/home" YMIR_HOARD="$T/home/hodd"
unset YMIR_PERMISSIONS
mkdir -p "$HOME" "$YMIR_HOME/config" "$YMIR_HOME/hodd/identity"
F="$YMIR_HOME/config/permissions.yaml"
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n     %s\n' "$1" "${2-}"; fail=1; }
run() { bash "$P" "$@" 2>&1; }
is() { local want="$1" label="$2"; shift 2; out="$(run "$@")"; rc=$?; [ "$rc" = "$want" ] && ok "$label" || bad "$label" "rc=$rc $out"; }

[ "$(run path)" = "$F" ] && ok "the file is the home's config/permissions.yaml" || bad "path" "$(run path)"
is 3 "no file: nothing is answered, and the caller keeps its own setting" get review.model
is 3 "no file: check says so" check

cp "$ROOT/config/permissions.yaml.example" "$F"
is 0 "the shipped example passes its own schema" check
grep -q 'declared but read by no door yet: tools, autonomy, outbound' <<<"$out" && ok "check names every section nothing reads" || bad "unread" "$out"
is 3 "an unset key is not answered" get review.model

printf 'version: 1\n' > "$F"
out="$(run effective --project anything)"
{ grep -q '"merge.stage","dev"' <<<"$out" && grep -q '"merge.rule","keeper"' <<<"$out" && grep -q '"tools.mode","ask"' <<<"$out" && grep -q '"outbound","ask"' <<<"$out"; } \
  && ok "an empty file gives the safe defaults, and the merge keeps today's road (keeper)" || bad "defaults" "$out"

printf 'projects:\n  - id: kept\n    handling: {lifecycle: {value: archived}}\n  - id: owed\n    handling: {lifecycle: {status: OWED}}\n' > "$YMIR_HOME/hodd/identity/projects.yaml"
printf 'version: 1\nmerge:\n  default_stage: dev\n  projects:\n    pinned: {stage: stable}\n' > "$F"
stage() { run effective --project "$1" | grep -o '"merge.stage","[a-z]*"' ; }
[ "$(stage pinned)" = '"merge.stage","stable"' ] && ok "the file's own project stage wins" || bad "own stage" "$(stage pinned)"
[ "$(stage kept)" = '"merge.stage","archived"' ] && ok "the registry's lifecycle beats the default stage" || bad "lifecycle" "$(stage kept)"
[ "$(stage owed)" = '"merge.stage","dev"' ] && ok "an owed lifecycle falls to the default stage" || bad "owed" "$(stage owed)"
printf 'version: 1\nautonomy: {stop: true, agents: {a: alone}}\n' > "$F"
out="$(run explain a --on heart)"; grep -q 'autonomy = ask (from autonomy.stop' <<<"$out" && ok "the stop switch overrides every agent" || bad "stop" "$out"

for case in 'version: 2' 'version: 1
tools: {default: everything}' 'version: 1
merg: {}' 'version: 1
tools: {default: ask}
tools: {default: full}' 'version: 1
review: {model: "x; rm -rf /"}' ': : :' ''; do
  printf '%s\n' "$case" > "$F"; is 1 "refused: ${case//$'\n'/ | }" effective
done
printf 'version: 1\ntools: {default: everything}\n' > "$F"
out="$(run get tools.default)"; { [ $? = 1 ] && ! grep -qx everything <<<"$out"; } && ok "nothing is answered from an invalid file" || bad "invalid get" "$out"

# the reader writes nothing
printf 'version: 1\nreview: {harness: claude, model: claude/claude-opus-5-5, effort: max}\n' > "$F"
before="$(find "$T" -type f -exec cksum {} + | sort)"
run check >/dev/null; run effective >/dev/null; run explain forseti >/dev/null
[ "$(find "$T" -type f -exec cksum {} + | sort)" = "$before" ] && ok "reading changes no file" || bad "a file changed"
[ "$(run get review.model)" = claude/claude-opus-5-5 ] && ok "get answers the value" || bad "get" "$(run get review.model)"

# the review spawn reads review.* from the file, and seats no judge on a file it cannot read
mkdir -p "$T/bin" "$T/state" "$YMIR_HOME/hodd/data"
printf '#!/usr/bin/env bash\ncase "$*" in *"-q .headRefOid"*) echo 0123456789abcdef0123456789abcdef01234567 ;; *) echo %s ;; esac\n' \
  "'{\"headRefOid\":\"0123456789abcdef0123456789abcdef01234567\",\"headRefName\":\"b\",\"mergeable\":\"MERGEABLE\"}'" > "$T/bin/gh"
chmod +x "$T/bin/gh"; export PATH="$T/bin:$PATH" YMIR_STATE_DIR="$T/state"
spawn() { env -u YMIR_REVIEW_HARNESS -u YMIR_REVIEW_MODEL -u YMIR_REVIEW_EFFORT BROKK_STATE_OVERRIDE="$T/state" \
  bash "$ROOT/bin/agents/eindri-review-spawn.sh" --pr https://github.com/o/r/pull/1 --project "$ROOT" --dry-run 2>&1; }
out="$(spawn)"
{ grep -q 'claude/claude-opus-5-5' <<<"$out" && grep -qE 'effort[ =]+max|"max"' <<<"$out"; } && ok "the review spawn takes the file's model and effort" || bad "spawn" "$out"
out="$(YMIR_REVIEW_MODEL=claude/claude-haiku-5-5 BROKK_STATE_OVERRIDE="$T/state" bash "$ROOT/bin/agents/eindri-review-spawn.sh" --pr https://github.com/o/r/pull/1 --project "$ROOT" --dry-run 2>&1)"
grep -q 'claude/claude-haiku-5-5' <<<"$out" && ok "one run's YMIR_REVIEW_MODEL still wins" || bad "override" "$out"
printf 'version: 9\n' > "$F"; out="$(spawn)"; rc=$?
{ [ "$rc" != 0 ] && grep -q 'no judge is seated' <<<"$out"; } && ok "an invalid file seats no judge, and says why" || bad "invalid spawn" "rc=$rc $out"

# the guard (plan 394 point 4): an agent's write to the permissions file is denied; any other path passes
H="$ROOT/.claude/hooks/permissions-write.sh"
out="$(printf '{"tool_input":{"file_path":"%s"}}' "$T/home/config/permissions.yaml" | YMIR_HOME="$T/home" bash "$H")"
grep -q '"permissionDecision": "deny"' <<<"$out" && grep -q 'decision.sh' <<<"$out" \
  && ok "an agent's write to the permissions file is denied, and the decision road is named" || bad "guard deny" "$out"
out="$(printf '{"tool_input":{"file_path":"%s"}}' "$T/elsewhere.yaml" | YMIR_HOME="$T/home" bash "$H")"
[ -z "$out" ] && ok "a write anywhere else passes" || bad "guard pass" "$out"
out="$(printf '{"tool_input":{"file_path":"/x/y.yaml"}}' | YMIR_PERMISSIONS=/x/y.yaml bash "$H")"
grep -q deny <<<"$out" && ok "a permissions file named by YMIR_PERMISSIONS is guarded too" || bad "guard env" "$out"
exit "$fail"
