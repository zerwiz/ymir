#!/usr/bin/env bash
# test_shared_checks.sh — the shared delivery checks refuse what they name and pass what is right (plan 391 phase 3).
set -u
ROOT="$(CDPATH='' command cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
C="$ROOT/bin/forge/shared-checks.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0; ok() { printf 'ok   %s\n' "$1"; }; bad() { printf 'FAIL %s\n' "$1"; fail=1; }

g() { git -C "$T/r" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
git init -q -b main "$T/r"
echo a > "$T/r/a"; g add a; g commit -qm first; base="$(g rev-parse HEAD)"
g checkout -qb work; echo b > "$T/r/a"; g commit -qam "change a"

(cd "$T/r" && bash "$C" fix-note "$base" HEAD) >/dev/null 2>&1; [ $? = 1 ] && ok "a change with no fix note is refused" || bad "no fix note passed"
mkdir -p "$T/r/docs/fixes/x"; echo n > "$T/r/docs/fixes/x/INDEX.md"; g add docs; g commit -qm index
(cd "$T/r" && bash "$C" fix-note "$base" HEAD) >/dev/null 2>&1; [ $? = 1 ] && ok "a generated index is not a fix note" || bad "an index counted as a note"
echo n > "$T/r/docs/fixes/x/2026-01-01-a.md"; g add docs; g commit -qm note
(cd "$T/r" && bash "$C" fix-note "$base" HEAD) >/dev/null && ok "a change with a fix note passes" || bad "a fix note was refused"
(cd "$T/r" && bash "$C" fix-note nosuchref HEAD) >/dev/null 2>&1; [ $? = 2 ] && ok "a base that cannot be read is not a pass" || bad "unreadable base passed"

printf '## Summary\n\nWhat and why.\n' > "$T/good"
printf '## Summary\n\n<!-- What does this change? -->\n\n## Checklist\n' > "$T/empty"
printf 'fixes it\n' > "$T/nohead"
(cd "$T/r" && bash "$C" pr-body "$T/good") >/dev/null && ok "a filled Summary passes" || bad "a good body was refused"
(cd "$T/r" && bash "$C" pr-body "$T/empty") >/dev/null 2>&1; [ $? = 1 ] && ok "an untouched template is refused" || bad "template passed"
(cd "$T/r" && bash "$C" pr-body "$T/nohead") >/dev/null 2>&1; [ $? = 1 ] && ok "a body with no Summary is refused" || bad "no heading passed"

(cd "$T/r" && bash "$C" attribution "$base" HEAD "$T/good") >/dev/null && ok "clean commits and body pass" || bad "clean refused"
printf '## Summary\n\nx\n\nGenerated with [Claude Code](https://claude.com/claude-code)\n' > "$T/sig"
(cd "$T/r" && bash "$C" attribution "$base" HEAD "$T/sig") >/dev/null 2>&1; [ $? = 1 ] && ok "a generated-with line in the body is refused" || bad "body attribution passed"
echo c > "$T/r/a"; g commit -qam "$(printf 'c\n\nCo-Authored-By: Claude <noreply@anthropic.com>')"
(cd "$T/r" && bash "$C" attribution "$base" HEAD "$T/good") >/dev/null 2>&1; [ $? = 1 ] && ok "a model co-author trailer is refused" || bad "commit attribution passed"

# one file adopts it: the caller names the reusable workflow, which offers workflow_call and runs these checks
W="$ROOT/.github/workflows/shared-delivery.yml"; K="$ROOT/.agents/assets/templates/delivery-caller.yml"
python3 - "$W" "$K" <<'PY' && ok "the reusable workflow and the one-file caller agree" || bad "workflow or caller wrong"
import sys, yaml
wf, caller = (yaml.safe_load(open(p)) for p in sys.argv[1:3])
on = wf.get("on", wf.get(True))
assert "workflow_call" in on
steps = " ".join(s.get("run", "") for j in wf["jobs"].values() for s in j["steps"])
for verb in ("fix-note", "pr-body", "attribution"):
    assert f"shared-checks.sh\" {verb}" in steps, verb
assert "gitleaks" in steps
# nothing the pull request controls is pasted into a shell line
assert "github.event.pull_request.body }}" not in steps and "pull_request.title" not in steps
(job,) = caller["jobs"].values()
assert job["uses"].endswith("/.github/workflows/shared-delivery.yml@main")
assert set(job.get("with", {})) <= set(on["workflow_call"].get("inputs", {}))
PY
exit "$fail"
