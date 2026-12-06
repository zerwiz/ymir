# Gates: the capabilities register stops forking hundreds of thousands of processes

**2026-12-06. At the operator's word, after box-watch paged "891 new processes or threads a second" overnight.**

## What was measured

`bin/gates/capabilities.sh` asked `grep -qlF name file` for every door against every naming file, and for every
module against every test file. One run took 264 s, and the box made about 592,000 processes meanwhile. It runs inside
every proof of a new `main` (the update loop's `ci-verify.sh`), so each merge caused minutes of ~500 forks a second.

## What changed

The naming files and the Python test files are each joined once into a temp file, each file ended by a newline so no
match spans two files. Each door or module then costs one `grep -qF`. The verdicts are the same question asked the same
way.

## Tests

Old against new on the same tree: the register (`.agents/assets/agents/capabilities.md`) and every fragment are
byte-identical. The run took 19 s with about 46,000 processes on the box, against 264 s and about 592,000.

The arm's 5-second sweep (the other half of the overnight page) is fixed in PR #1009, not here.
