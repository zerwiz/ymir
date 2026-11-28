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
