# Public signature (PR identity)

Agents open PRs through `bin/forge/pr-open.sh`, which renders a six-line signature block and refuses leaks.

## Commands
- `bin/forge/pr-open.sh --role <agent> --house <h> --fleet <f> --errand <id> --authority "..." --proves "..." --title ... --body-file ... [--dry-run]`
- `bin/gates/guards/pr-identity-guard.sh <pr> | --ci`

## Which pull request is read, and what an unread one says

A number alone is answered by the clone the shell stands in, so a caller holding another repository's number judged the
same-numbered pull request there — or read nothing and was told clean. Set `GH_REPO=<owner>/<repo>` (the worker's finish
act does, out of the pull request URL) and the ward passes it to `gh` as `-R`. A pull request `gh` cannot read is **not
checked**: exit 3, with the repository and number it could not read. It is never reported clean.

## Names of models and tools stay out of prose

A pull request title, a pull request body and every commit message may not name a model, a model maker or an agent
harness (RULES/53). The door refuses with the line and the word. Say "the agent harness" or "the worker"; put a path or
flag in `backticks` and it passes. The word list is `bin/gates/maker-words.txt`; a reasoned exception goes in
`bin/gates/maker-allow.txt`. The collaboration kit carries the same ward to client repositories.

## CHANGE LOG

- 2026-11-12 — review-mend: added missing heading for #699
- 2026-12-11 — forseti (rework errand `rework-1039-3d23ef9`): said which repository the number is read in (`GH_REPO`)
  and that an unread pull request is `not checked`, never clean. Source: the judge of #1039, item 2.
