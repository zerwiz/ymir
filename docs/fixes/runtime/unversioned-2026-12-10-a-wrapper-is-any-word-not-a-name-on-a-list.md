# runtime · unversioned · 2026-12-10 — a wrapper is any word before the program, not a name on a list

The judge's third and fourth rework items on PR #1035 (head `486f6d12c`). The push guard reads a command into its
simple commands and judges each one, but it only found the program when the program was the FIRST word, or when the
word before it was one of the ten names in `_WRAPPERS`. Anything else was read as a command the guard did not know.

### What was wrong

- **Item 1 — the wrapper list was the fence.** `nice` is not in `_WRAPPERS`, so `nice git push origin main` was read as
  a command called `nice` and allowed. So were `nice -n 5`, `ionice -c3`, `doas`, `flock <file>`, `taskset <mask>`,
  `chrt <prio>`, `xargs`, `watch -n1` and `systemd-run --user` — every one of them a push to `main` on a real shell.
  This is the same class as the deleted profile wildcards: the guard, not the fence, must refuse it, or nothing does.
- **Item 1 — `heads/main`.** `_judge_push` stripped `refs/heads/` from a refspec's target but not `heads/`, so
  `git push origin HEAD:heads/main` was allowed even though git resolves `heads/main` to `refs/heads/main`.
- **Item 2 — `bash -c --`.** The shell branch judged the word right after any short flag containing `c`. With
  `bash -c -- 'git push origin main'` that word is the shell's own end-of-options `--`, which judged as the command
  `--` and returned. The real command was never read.

### What changed

- `_judge_argv` no longer asks whether the first word is a wrapper it knows. If the first word is not a program the
  guard reads (`git`, `gh`, a shell, `eval`, or a `$VAR` spelling of gh), it walks the argv to the FIRST word that is
  one and judges from there. The list of wrappers is not extended by a single name: `nice`, `doas`, `flock`, `taskset`,
  `chrt`, `xargs`, `watch`, `systemd-run` and anything else work because the rule is about the program, not the wrapper.
  `_WRAPPERS`/`_option_end` stay, so a known wrapper's own options are still skipped before the scan.
- The scan also catches a wrapped shell: `nice bash -c -- 'git push origin main'` is refused.
- `_judge_push` strips `refs/heads/` and then `heads/`, so `HEAD:heads/main` is judged as `main`. A branch whose own
  name is not a `heads/` prefix — `eindri/heads-fix` — is untouched.
- The shell branch skips a `--` after `-c` (and any run of them) and judges the first word after it. `bash -c '…'`
  and `bash -c -- '…'` are the same command.

### Proof

- `cd src && for c in …` on the twelve spellings the judge named: before this change every one exited 0 (allowed);
  after it every one exits 2 (refused) with `a push to main — a change leaves by pull request from its own branch`.
- `cd src && python3 -m unittest ymir_runtime.tests.test_push_guard` — 9 tests, OK. `GUARD_REFUSED` carries the twelve
  spellings plus `nice xargs gh pr merge 12` and `nice bash -c -- 'git push upstream main'`; `GUARD_ALLOWED` carries
  their honest counterparts (`nice -n 5 git push -u origin eindri/x`, `xargs git log --oneline -1`,
  `watch -n1 git status --short`, `bash -c -- 'git push origin eindri/x'`, `git push origin eindri/heads-fix`).
- `bash tests/test_claude_seat_roles.sh` — `33 passed, 0 failed`, with the same spellings in the raw-deny list and the
  honest counterparts in the plain list, decided by the profile's rules and the guard together as Claude Code reads them.

### Not changed

- The guard still reads the whole command line, so a word that merely LOOKS like a program is judged as one:
  `echo git push origin main` is refused. That is the same trade the guard already made for `echo $(gh pr merge 12)`
  — a little precision given up for one rule, and the safe side of it.
- Refusals from the harness's own automatic permission classifier still sit outside these profiles.

## CHANGE LOG

- 2026-12-10 — written by the rework errand `rework-1035-486f6d1` answering the judge's items 1 and 2 on PR #1035
  (source: the rework brief and the judge's verdict on head `486f6d12c`).
