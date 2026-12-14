# Recover a machine or a home

A template. Copy it into your own home and fill in each `<…>`.

## When to use

A machine is lost, or its data is damaged.

## Before you start

- Where the backups are: `<backup location>`.
- Who holds the key that opens the sealed values: `<role>`. The key is never written here.
- Which machine keeps the live record: `<role>`.

## Steps

1. Stop writers on the damaged machine.
2. Install Ymir on the new machine, then clone the private home from `<remote>`.
3. Restore databases from the newest backup that opens: `<restore command>`.
4. Bring services up one at a time, checking each.

## Check it worked

- The newest record on the restored machine is as recent as the backup says.
- `bin/agents/eir-doctor.sh` is green.

## If it fails

- Do not overwrite the only copy. Copy it aside first.
- Tell the operator what is lost and since when.

## CHANGE LOG

- 2026-12-14 — written for plan 362 (errand plans-362-377).
