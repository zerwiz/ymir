#!/usr/bin/env bash
# test_acclaim_evidence.sh — the Veil, part 1 (plan 350 B1): evidence or no "done".
# A done act with no evidence, or with evidence that fails, ends `unproven`: the status line says
# so, the wake says UNPROVEN, the review is not seated, and the report carries a Veil id the arm
# holder answers. With green evidence it is `done`, and the shelf carries each command and its output.
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
pass=0; fail=0
ok()  { printf '  PASS %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
st="$T/state"; repo="$T/repo"; mkdir -p "$st" "$repo"
git -C "$repo" init -q -b main && git -C "$repo" -c user.email=a@example.org -c user.name=ada commit -q --allow-empty -m base
git -C "$repo" checkout -q -b eindri/t1 && git -C "$repo" -c user.email=a@example.org -c user.name=ada commit -q --allow-empty -m work
printf 'mode=local-only\nworktree=%s\n' "$repo" >"$st/t1.meta"; cp "$st/t1.meta" "$st/t2.meta"; cp "$st/t1.meta" "$st/t3.meta"
A=(env "BROKK_STATE_OVERRIDE=$st" YMIR_AUTO_REVIEW=off YMIR_NO_INJECT=1 VEIL_PR_CHECKS=off "YMIR_ACCLAIM_WELL=$T/no-well"
   "VEIL_TELL_DOOR=$T/none" "VEIL_PANE_DOOR=$T/none" "VEIL_REPLY_DOOR=$T/none" bash "$root/bin/agents/eindri-acclaim.sh")
echo "test_acclaim_evidence"

out="$("${A[@]}" t1 --terminal done --line "fixed the door" 2>&1)"; rc=$?
[ "$rc" = 5 ] && ok "done with no evidence exits 5" || bad "rc=$rc: $out"
tail -n1 "$st/t1.status" | grep -q '^unproven: ' && ok "the status line says unproven, never done" || bad "status: $(tail -n1 "$st/t1.status")"
grep -q 'eindri t1 UNPROVEN' "$st/.wake-queue" && ok "the wake says UNPROVEN" || bad "wake: $(cat "$st/.wake-queue")"
grep -q 'none given' "$st/eindri-reports/t1.md" && ok "the shelf says no evidence was given" || bad "shelf"
grep -q '"kind": "finding"' "$st/veil/ledger.jsonl" 2>/dev/null && ok "the arm holder is told through the Veil (a finding with an id)" || bad "veil ledger: $(cat "$st/veil/ledger.jsonl" 2>/dev/null)"
grep -q 'veil.sh received veil-' "$st/.wake-queue" && ok "the wake carries the id the holder answers with" || bad "no id in wake"

out="$("${A[@]}" t2 --terminal done --evidence "echo 3 passed" --evidence "false" --line "fixed two things" 2>&1)"; rc=$?
[ "$rc" = 5 ] && tail -n1 "$st/t2.status" | grep -q 'evidence 2 exited 1' && ok "a failing evidence command makes it unproven, naming which" || bad "t2: rc=$rc $(tail -n1 "$st/t2.status")"

out="$("${A[@]}" t3 --terminal done --evidence "echo 12 passed, 0 failed" --line "built it" 2>&1)"; rc=$?
[ "$rc" = 0 ] && tail -n1 "$st/t3.status" | grep -q '^done: ' && ok "green evidence: done" || bad "t3: rc=$rc $out"
grep -q '12 passed, 0 failed' "$st/eindri-reports/t3.md" && grep -q '^## Evidence' "$st/eindri-reports/t3.md" \
  && ok "the shelf files the command and its output" || bad "t3 shelf: $(cat "$st/eindri-reports/t3.md")"
grep -q '^## Record' "$st/eindri-reports/t3.md" && ok "the record is still written" || bad "no record"

# the PR body is judged by the identity ward before the worker leaves (2026-12-10)
cp "$st/t1.meta" "$st/t6.meta"; cp "$st/t1.meta" "$st/t7.meta"
printf '#!/usr/bin/env bash\necho "refused: maker: line 3: a maker named"\nexit 1\n' >"$T/idrefuse"
printf '#!/usr/bin/env bash\necho "pr-identity-guard: clean"\nexit 0\n' >"$T/idclean"
out="$(VEIL_PR_IDENTITY_DOOR="$T/idrefuse" "${A[@]}" t6 --terminal done --evidence true --line "opened https://github.com/acme/widget/pull/7" 2>&1)"; rc=$?
[ "$rc" = 5 ] && tail -n1 "$st/t6.status" | grep -q 'refused by the identity ward' && ok "a PR body the identity ward refuses makes the act unproven" || bad "t6: rc=$rc $(tail -n1 "$st/t6.status")"
grep -q 'a maker named' "$st/eindri-reports/t6.md" && ok "the shelf carries the ward's own refusal" || bad "t6 shelf"
out="$(VEIL_PR_IDENTITY_DOOR="$T/idclean" "${A[@]}" t7 --terminal done --evidence true --line "opened https://github.com/acme/widget/pull/7" 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -qE 'clean \(identity ward(, [^)]*)?\)' "$st/eindri-reports/t7.md" && ok "a clean PR body is done, and the shelf says so" || bad "t7: rc=$rc $out"

# WHICH REPOSITORY, AND WHETHER IT WAS READ AT ALL (judge of #1039, 2026-12-10). The ward used to be called
# with the number alone, in the worker's clone: it judged the same-numbered pull request of THIS repository, or
# read nothing and said clean. GH_REPO now carries the owner/repo out of the URL, and an unread PR is not checked.
cp "$st/t1.meta" "$st/t8.meta"; cp "$st/t1.meta" "$st/t10.meta"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "ghrepo=${GH_REPO:-unset} n=$1" >>%s\nexit 0\n' "$T/idrepo.log" >"$T/idrepo"
printf '#!/usr/bin/env bash\necho "pr-identity-guard: not checked - gh could not read acme/widget#7"\nexit 3\n' >"$T/idunread"
out="$(VEIL_PR_IDENTITY_DOOR="$T/idrepo" "${A[@]}" t8 --terminal done --evidence true --line "opened https://github.com/acme/widget/pull/7" 2>&1)"; rc=$?
[ "$rc" = 0 ] && grep -q 'ghrepo=acme/widget n=7' "$T/idrepo.log" 2>/dev/null && ok "the ward is told GH_REPO from the PR URL, with the number" || bad "t8: rc=$rc $(cat "$T/idrepo.log" 2>/dev/null) $out"
out="$(VEIL_PR_IDENTITY_DOOR="$T/idunread" "${A[@]}" t10 --terminal done --evidence true --line "opened https://github.com/acme/widget/pull/7" 2>&1)"; rc=$?
grep -q 'not checked' "$st/eindri-reports/t10.md" && ! grep -qE 'clean \(identity ward' "$st/eindri-reports/t10.md" \
  && ok "a PR body the ward could not read is 'not checked', never clean" || bad "t10 shelf: $(cat "$st/eindri-reports/t10.md" 2>/dev/null)"
grep -q 'could not read acme/widget#7' "$st/eindri-reports/t10.md" && ok "the shelf carries the ward's own reason" || bad "t10 reason: $(cat "$st/eindri-reports/t10.md" 2>/dev/null)"

# the unproven errand proves itself later: done replaces the unproven shelf and wakes again
out="$("${A[@]}" t1 --terminal done --evidence "true" --line "fixed the door, proven" 2>&1)"; rc=$?
[ "$rc" = 0 ] && tail -n1 "$st/t1.status" | grep -q '^done: ' && ok "an unproven errand can prove itself afterwards" || bad "t1 again: rc=$rc"
grep -q '\[unproven' "$st/eindri-reports/t1.md" && bad "the old unproven shelf survived" || ok "the proven shelf replaces the unproven one"
[ "$(grep -c 'eindri t1 ' "$st/.wake-queue")" -ge 2 ] && ok "the proof wakes the helm again" || bad "no second wake"

# the sweep filed a guess first; the worker's done replaces the guess and KEEPS its evidence and record
cp "$st/t1.meta" "$st/t5.meta"
printf '# t5 — finished without a terminal word\n\nthe pane went quiet\n' >"$st/eindri-reports/t5.md"
out="$("${A[@]}" t5 --terminal done --evidence "echo 7 passed" --line "built five" 2>&1)"; rc=$?
grep -q 'finished without a terminal word' "$st/eindri-reports/t5.md" && bad "the sweep's guess survived" || ok "the sweep's guess is replaced by the worker's word"
grep -q '^## Evidence' "$st/eindri-reports/t5.md" && grep -q '7 passed' "$st/eindri-reports/t5.md" && grep -q '^## Record' "$st/eindri-reports/t5.md" \
  && ok "the evidence and the record survive the heal" || bad "heal lost the proof: $(cat "$st/eindri-reports/t5.md")"

out="$(VEIL_EVIDENCE=off "${A[@]}" t9 --terminal done --line "overridden" 2>&1)"; rc=$?
[ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'VEIL_EVIDENCE=off' && ok "the override is loud" || bad "override: rc=$rc $out"
echo "test_acclaim_evidence: $pass passed, $fail failed"
[ "$fail" = 0 ]
