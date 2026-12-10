# runtime · unversioned · 2026-12-10 — the push guard reads `--repo`, backticks and a wrapper's options

The judge's first two rework items on PR #1035 (head `b45299b7f`). `src/ymir_runtime/push_guard.py` was installed to
replace the whole-line profile rules; three holes in it let a push reach `main` while the profile's wildcards, not the
guard, refused the plain spelling.

### What was wrong

- `_judge_push` read the first positional as the remote. `git push --repo origin main` names its remote in the flag, so
  `origin` was never a positional and `main` became the remote — nothing was judged. Both `--repo origin main` and
  `--repo=origin main` were allowed, and the profile rules that used to refuse them (`Bash(*git push* main)`,
  `Bash(*git push* main *)`) were deleted by this pull request. That is a regression, not a simplification.
- `judge()` judged `$(…)` bodies but not the older `` `…` `` spelling, though its docstring promised command
  substitution was judged: `` `git push origin main` `` was allowed.
- `_unwrap` skipped the wrapper word `sudo` but not its options, so `sudo -u x git push origin main` was read as a
  command it did not recognise. `env -i …`, `time -p …` and `timeout -s KILL 30 …` had the same hole.

### What changed

- `_judge_push`: a named remote (`--repo`, `--repo=<x>`) is recorded, and then EVERY positional is a refspec; only with
  no named remote is the first positional the remote. `git push --repo origin eindri/x` still passes.
- `judge()`: backtick bodies are read with the same regex shape as `$(…)` bodies, at the same depth.
- `_unwrap()`: the wrapper loop now skips each wrapper's own options through `_option_end()` and
  `_WRAPPER_VALUE_OPTIONS` — for `sudo`, `env`, `exec`, `time`, `stdbuf` and `timeout`, the flags and the values they
  take — before the command the wrapper runs is judged. `sudo -- git …` is read past the wrapper's end-of-options, and
  `timeout` still skips its duration. A wrapper with no entry in the map skips its flag words alone, so `command -v git`
  is unchanged.

### Proof

- `cd src && python3 -m unittest ymir_runtime.tests.test_push_guard` — 9 tests, OK. The new `GUARD_REFUSED` cases
  assert the guard ALONE refuses each hole (`judge()` non-empty), because the profile's wildcard is what masked them.
- `bash tests/test_claude_seat_roles.sh` — `33 passed, 0 failed`, with both `--repo` spellings, the backtick form and
  `sudo -u x git push origin main` in the raw-deny list.
- The engine suite is unchanged by this repair: `cd src && python3 -m unittest discover -s . -p 'test_*.py' -t .`
  fails the same 16 tests as untouched `origin/main`, none new.

### Not changed

- Refusals from the harness's automatic permission classifier are still outside these profiles.
- A backtick pair inside a single-quoted string is judged as a command, as a `$(…)` pair already was: the guard gives
  up a little precision to keep one rule for both spellings, and both spellings stay safe.
- Seen on the way, not mended here: `test_choose_reads_the_table` (`src/ymir_runtime/tests/test_dispatch.py`) reads the
  roles table from `paths.resolve().root`, so on a seat whose environment sets `BROKK_HOME` to another tree it asserts
  against THAT tree's `.agents/roles.yaml`. Unsetting `BROKK_HOME`/`BROKK_ROOT_OVERRIDE` — as CI does — passes it.

## CHANGE LOG

- 2026-12-10 — written by the rework errand `rework-1035-b45299b` answering the judge's items 1 and 2 on PR #1035
  (source: the rework brief and the judge's verdict on head `b45299b7f`).
