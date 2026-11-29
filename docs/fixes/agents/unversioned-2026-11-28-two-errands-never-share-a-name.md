## agents · unversioned · 2026-11-28 — two errands never share a name

An errand started without `--id` was named by the first 24 characters of its request. Errands that opened with
the same words took one name, so they shared one worktree and sender record, and each overwrote the last brief.

### What changed

- `bin/agents/eindri-start.sh` — a name that was cut carries a checksum of the whole request. A name already taken
  gets the next number, reserved by creating its marker. An errand named with `--id` keeps that name, and
  `--dry-run` reserves nothing.

### Proof

`bash bin/seat/tests/test_seat_launch_and_names.sh` starts two requests with the same opening words, then one of
them again, and reads three names and the briefs.

## CHANGE LOG

- 2026-11-28 — review-mend: added missing heading for #983
