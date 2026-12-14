## agents · unversioned · 2026-12-14 — one idle look is not a finish

The handoff sweep filed a worker as "finished without a terminal word" on a single idle reading of its pane: one seat
was swept seconds after it was seated, another while it was working.

### What changed

- `bin/agents/eindri-handoff.sh` judges a silent seat only when it read idle on an earlier sweep too, at least
  `EINDRI_HANDOFF_IDLE_SECS` (180) before. A seat seen working forgets the earlier reading. `0` judges at once.

Test: `bin/agents/tests/test_handoff_two_looks.sh` (fails on the code before). The sweep-cost and review-verdict tests
set the wait to 0, since they prove something else.
