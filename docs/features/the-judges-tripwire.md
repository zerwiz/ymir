# The judge's tripwire: a planted worker file voids the verdict

This page explains the comment "the verdict is void: a worker file is planted in the judge's tree".

## What it is

A judge grades the result, never the worker's story. Before an approval is merged, the tree the judge worked in is
searched for a worker's file that the default branch did not put there. If one is found, nothing merges. The pull
request gets one comment naming the file, and the arm holder is woken.

## Which files count

`REPORT.md`, `PLAN.md`, `NOTES.md`, `brief.md`, anything under `.eindri/`, and the judged errand's status file. A file
of the repository's own, left unchanged, does not count. Neither does a file inside installed dependencies.

## By hand

`bin/ymir tripwire <tree>` exits 0 when the tree is clean, 1 when the wire is tripped, and 2 when the tree cannot be
searched.

## After a void

Remove the file from the judge's tree and push a new head. The new head is judged again.

## CHANGE LOG

- **2026-12-12**: an Eindri (errand wave1-1-11-judge-tripwire) wrote this page with the change it describes (plan 387,
  build queue row 1.11).
