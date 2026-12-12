# The judge seat passed an argv that the start shape could not spawn

**Symptom.** On the heart, `review-seat.service` failed every five minutes with
`herdr agent start failed in <clone> (model …, shape legacy) — Unable to spawn --model because:
No viable candidates found in PATH …`. No judge seat existed, so every open pull request queued
behind a keeper that could not start, and the review timer asked a seat that was never there.

**Root cause.** The installed `herdr` is 0.7.4. Its `agent start` takes everything after `--` as the
process argv, first element included. The keeper sent `-- --model <model> --append-system-prompt …`,
so the first element was a flag, not a program, and the spawn looked for an executable named
`--model`. The newer shape (`--kind pi --pane …`) is a different call and was never reached here.

**Fix.** The legacy branch now sends `-- pi --model …`: the argv starts with the harness binary the
shape means. Measured on the heart before writing it: `herdr agent start <name> --cwd <dir> -- pi
--help` starts, and `herdr agent list` shows the agent with `argv: ["pi","--help"]`.

**Verification.** `bin/forge/tests/test_review_seat_keeper.sh`: 27 passed, 0 failed. The keeper's
own probe decides the shape from `herdr agent start --help`, so a 0.9 host still takes the other
branch.

**Guard.** The keeper test asserts the argv a fake `herdr` receives starts with the harness binary
in the legacy branch; a bare flag as the first element fails the test.
