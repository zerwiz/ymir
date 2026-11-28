# Every bin script says what it is

**What it is.** Each script under `bin/` answers `--help` with one line and does nothing else. The generated index
says what each file is for and what state it is in.

## Ask a script

```sh
bin/<folder>/<script>.sh --help
```

Some scripts already printed longer help, and still do. A script that hands its arguments to another program
passes `--help` on to that program.

## Read the index

```sh
bin/gates/inventory.sh
```

It writes `bin/README.md` and one `INDEX.md` for each folder. Nothing is run to build it.

| state | meaning |
|---|---|
| `broken` | the file does not parse |
| `forward` | a stub that points to the new home |
| `copy` | byte for byte the same as another file |
| `no-caller` | nothing outside tests and fix notes names it; check units, cron and key bindings before judging it |
| `tested` | a test names it; run the test to know that it passes |
| `unproven` | no test names it |

## Add a script

Give it a header comment. If it does not read `--help` itself, stamp it:

```sh
bin/gates/help-line.py --write bin/<folder>/<script>.sh
```

## Exit codes

`0` done. `1` failed, or something was found. `2` wrong usage. Older scripts may use further codes, listed in their
own header.

## When something is wrong

- **The `bin-help` gate fails.** Run the `--write` command above for the file it names, or add the file to
  `bin/gates/registers/help-exempt.tsv` with the reason.
- **The `inventory` gate fails.** It names the file: add a header, or mend the syntax.

## CHANGE LOG

- 2026-11-28 — written.
