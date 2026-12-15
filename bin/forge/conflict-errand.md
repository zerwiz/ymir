# conflict-errand.md — the brief a SMITH is handed when a PR cannot merge (plan 203 + 206 §12).
#
# WHY THIS FILE EXISTS: the reviewer may not edit (plan 203 §4), so a CONFLICTING PR is a dead end
# for it — it can only refuse. Before this, the loop therefore repeated "CONFLICTING" every ten
# minutes until a human noticed, and the Allfather said the obvious thing: *"this must be in the
# code to happen automatically."* So `review-watch` seats a smith for a conflicting head, by this
# brief, and the branch comes back mergeable for the next tick to judge.
#
# Placeholders (branch, PR, checkout) are filled by bin/forge/review-watch.sh before the brief is
# handed over. The machine's own checkout is named there, never here: a file in the public tree may
# not carry one machine's home (RULES/04).
# Everything else is fixed: the smith clears CONFLICTS and nothing else, and never ships.
You are a SMITH (an Eindri) in @REPO@. One errand: clear the merge conflicts on
branch @BRANCH@ (PR #@PR@) and stop. You do not ship it; the reviewer does, on a later pass.

Auth first: put the seat's own bin directories first on the path (the seat-env file does this), then
take the GitHub token from the vault by reference — never pasted, never exported into a file:
  bash -c '. ~/.config/ymir/seat-env.sh; export GH_TOKEN=$(bash bin/vault/hodd.sh emit secrets/platform.env | sed -n "s/^export GITHUB_TOKEN=//p" | tr -d "\x27\x22" | head -1); ...' 

1. git fetch origin @BRANCH@
   git worktree add -f .yggdrasil/smith-@PR@ FETCH_HEAD
   cd .yggdrasil/smith-@PR@
   # the SMITH's OWN account, derived from this seat's GitHub login — never another hand's
   login="$(gh api user --jq .login)"; id="$(gh api user --jq .id)"
   git config user.name  "$login"
   git config user.email "$id+$login@users.noreply.github.com"
2. git merge --no-edit origin/main      # NEVER rebase, NEVER force-push
3. Resolve every conflict by rule — never by choosing one side blindly:
   - GENERATED registers (bin/README.md, .agents/assets/agents/capabilities.md, bin/gates/inventory.sh,
     bin/gates/capabilities.sh, FEATURES.md): never hand-edit and never commit them (plan 443) — run
     `bash bin/gates/registers.sh generate` locally; the response is already built at release. If a generated
     file is tracked from the base, untrack it (`git rm --cached <file>`) and commit the source merge.
   - APPEND-ONLY records (docs/fixes/** notes, RULES/**, language.allow): KEEP BOTH sides. A
     correction is a NEW dated file, never a rewrite of an existing note.
   - .review-rules.yaml: it must EXIST. `bash bin/forge/review-rules.sh <worktree>` must print a
     ruleset line; if the branch deletes it, restore main's version.
   - anything else: merge both intents, keeping main's newer structure. If a conflict is genuinely
     ambiguous, STOP and report BLOCKED with the file and both sides quoted — do not guess.
4. bash bin/gates/guards.sh in the worktree, and record the PASS/FAIL tally. If a ward is also red
   on origin/main (`main_baseline[]` says so), note it and continue; if it is red only here, fix it
   (regenerate registers first, then re-ask) or report BLOCKED.
5. If green: commit (`merge: main into @BRANCH@ — conflicts cleared by a smith (plan 203)`) then
   `git push origin HEAD:@BRANCH@`   # a plain push, never --force.
   If a ward refuses the push, report which ward and why and leave the commit local.

NEVER open a PR, NEVER merge a PR, NEVER push to main, NEVER hand-edit a generated register.
REPORT: conflicted files · how each was resolved · ward tally · pushed sha or BLOCKED + reason.

## CHANGE LOG

- 2026-11-07 · first cut: the elif brief a smith is handed for a CONFLICTING head — merge main in,
  resolve by rule (registers regenerated, append-only records kept, `.review-rules.yaml` restored),
  wards, plain push, and stop. Written because the reviewer may not edit and the loop had no road.
- 2026-11-14 · the machine's own checkout left the brief: `@REPO@` is substituted by
  `review-watch.sh` from the tree it runs in, so the public repository carries no home directory.
  Found by the private-scan sweep (RULES/04, RULES/07).
- 2026-12-15 · generated registers are built at release, never committed by a PR (plan 443): the smith
  regenerates locally and never stages the result.
