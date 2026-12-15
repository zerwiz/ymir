# hoard · unversioned · 2026-12-14 — no secrets door prints a value

## Why

A Plane API token was printed into an agent's session transcript and a scratch file by the secrets door
(problem P-0105). `hodd.sh emit`, `hodd.sh get`, `hodd-set.sh --get` and `envfile.py emit|get` all wrote values to
stdout, and `envfile.py set|del` without `--out` wrote the whole file there. A terminal check cannot help: an
agent's shell and a script's `$(…)` are both pipes.

## What

- **No verb writes a value to stdout.** `emit` and `get` need `--out <file>`. The file is a private regular file,
  written mode 0600. A symlink (so `/dev/stdout` and `/proc/self/fd/1`), a device, a pipe, a tty and the command's
  own redirected output are refused, before anything is decrypted when `--out` is missing.
- **`hodd.sh run <file> [--only A,B] -- <command>`** (new) puts the values in the child's environment.
- **`bin/vault/hodd-lib.sh`** (new) fills shell variables: `hodd_read`, `hodd_text`, `hodd_load`.
  **`bin/vault/hodd_read.py`** (new) does the same for Python. Every caller in this repository uses them.
- `groa-update` no longer tells a reader to decrypt the vault to the terminal to look for a token.
- Ported callers that had been reading nothing now read the key: they matched `KEY=` against `export KEY=` lines
  (the model-alias check, the scrape job), or ran a path that did not exist (the fleet rail).
- The voice head (`bin/voice/rodd-head.py`) reads its vault-named key through `hodd_read.read_key`.

## Breaking

`eval "$(bin/vault/hodd.sh emit …)"` is refused. Use `. bin/vault/hodd-lib.sh; hodd_load`. Updating a machine pulls
`main`, so **merge is deploy**: every consumer outside this repository that reads the door's stdout is ported and
merged before this is. Those are the home's `render-env.sh`, `prove.py` and Termux seating script, and the hall's
`wires.py` in `valaskjalf` and in `gimle`. Each port also works against the older door.

## Limit

`run` hands the values to the command you name. A command that prints its environment still prints them.

## Proof

`bash bin/vault/tests/test_no_door_prints_a_value.sh` plants a fake value and calls every door through a pipe, a
tty, a trace and each alias of stdout. It also checks that the voice head gets its key, and scans the tree for any
caller still reading the door's stdout, however it names the door (`bin/vault/tests/door_callers.py`, itself checked
on planted callers). It passes here and fails on the previous tree (35 of 51 checks).
