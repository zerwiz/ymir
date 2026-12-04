# The script audit: shell that fails without saying so

This page explains the read-only scan of the house's shell scripts.

## What it is

A shell script can stop or carry on after a failure and say nothing. `bin/gates/script-audit.py` reads every shell
script in the tree and reports the places where that can happen. It runs no script and changes no file.

## The commands

| Command | What it does |
|---|---|
| `bin/gates/script-audit.py` | Counts the findings of each kind. |
| `bin/gates/script-audit.py --list all` | Prints every finding with its file and line. |
| `bin/gates/script-audit.py --list duplicate-function` | Prints one kind only. |
| `bin/gates/script-audit.py --markdown report.md` | Writes the whole report to a file. |

Give paths after the options to scan only those files.

## The kinds

| Kind | Meaning |
|---|---|
| `duplicate-function` | A function is defined twice, so the later one silently replaces the earlier. |
| `errexit-no-trap` | `set -e` with no ERR trap. |
| `fatal-bare-grep` | Under `set -e`, a grep with no match ends the script. |
| `unguarded-state-write` | Without `set -e`, a failed state write is ignored. |
| `parks-without-notify` | Work is recorded as parked or blocked, and the file calls no notify road. |
| `syntax-error` | `bash -n` refuses the file. |

## Reading the result

A finding is a place to read, not a proven bug. The last line is `script-audit: OK scanned=<n> findings=<n>`. A
reader checks for that line; the absence of errors alone proves nothing. The scan exits 2 when it finds no script.

## CHANGE LOG

- **2026-11-28** — written with the change it describes.

## 2026-12-03 — loud stops, the reason a worker failed, the mutation run, and the ward (plan 389, phases 2 to 5)

**A stop says where.** Source the helper right after `set -e`:

```bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/bin/gates/loud-stop.sh" my-script cron
```

The script still stops where it would have. It now prints `my-script: stopped at line 12: <command> (exit 1)`, and
sends one notice through `bin/notify/send.sh` (keyed per script and line, so a repeating failure is one notice). Set
`YMIR_LOUD_STOP_NOTIFY=0` for a quiet manual run. Snótra's 42 service scripts and the seat clock carry it.

**A worker's failure is named.** A `failed:` wake and a dead-worker wake end with `[why: budget]`,
`[why: denied tool]`, `[why: crash]`, `[why: refusal]` or `[why: unknown]`, read from the status line and the
worker's report.

**A test proves itself by failing.**

```bash
bin/gates/mutation-run.sh --last 30      # the last 30 fixes that carry a test
bin/gates/mutation-run.sh --commit <sha>  # one fix
```

Each fix's code change is undone in a throwaway worktree, and the fix's tests run there. `red` is good. A test that
stays green with the bug put back is listed as `green — cannot fail`, and the run exits 1.

**The ward.** `bin/gates/guards/script-hardening-guard.sh` runs with the other tree wards. A new or changed script in
a folder named in `config/hardened-folders` must stop loudly and must parse. `--scan` judges every hardened folder.
To harden another folder, add its path to that file.
