# The session API's default port was a four-digit port

**Date:** 2026-12-10 · **Component:** records · **Found by:** the judge on pull request #1029, head `de102a9c1`

## What broke

`ymir sessions serve` shipped with `DEFAULT_PORT = 8325` in `src/ymir_runtime/sessions/api.py`. RULES/07 amendment C
says a new service never takes a well-known or four-digit default port: it takes a random five-digit number in
`10000–32767` (below the kernel's ephemeral range), checked free with `ss -ltnH`, recorded once as the documented
default that the app, the published port, the proxy and the health probe all read.

`8325` is four digits, so a new service could collide with it, and the documented default in
`docs/features/sessions.md` and in the pull request body repeated the same number.

## The fix

The default is `27431` — drawn with `shuf -i 10000-32767 -n 1` and confirmed free on this host with
`ss -ltnH | grep -w ":27431"`. It is recorded in one place, `api.DEFAULT_PORT`, and read by the CLI's `--port`
fallback and by `YMIR_SESSIONS_API_PORT`; the feature page and the pull request body name the same number, with the
reason.

An existing default changes only the default: `--port` and `YMIR_SESSIONS_API_PORT` still override it, so a machine
that already points at `8325` keeps working until it is moved by an operator's choice.

## Proof

`src/ymir_runtime/tests/test_sessions_scan.py` gains `ApiTest.test_the_default_port_is_a_random_five_digit_port`,
which fails on `8325` and passes on `27431`. The suite: `24 passed, 14 subtests passed`.

`bash bin/gates/guards.sh` on the changed paths: every ward `PASS`, the one `INHERITED` finding (`areas-guard`) names
files this push does not touch and is already red on `origin/main`.

## CHANGE LOG

- 2026-12-10 — written with the change it describes (errand rework-1029-de102a9, the judge's item on PR #1029).
