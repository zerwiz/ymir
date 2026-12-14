## notify · unversioned · 2026-12-14 — silencing the pull request watch holds

### Why
The watch keys each notice by the pull requests in it and the day, so every new set was a new group. Silencing one
notice never stopped the next (P-0077). `send.sh --family <name>` now names what a notice belongs to: the silence
button offers the family, and a silenced family stops every notice in it. The key still keeps two different
notices in one hour apart.

### Files
- `bin/notify/send.sh`
- `bin/forge/pr-watch.sh`
- `bin/notify/tests/test_silence_family.sh`
