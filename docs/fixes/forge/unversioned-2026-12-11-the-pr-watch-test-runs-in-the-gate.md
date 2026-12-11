# The pr-watch severity test runs in the gate

**Date:** 2026-12-11 · **Component:** forge (pull request 1048, the judge's item 2)

## What was wrong

`tests/forge/test_pr_watch_severity.py` proves that a new pull request is told at MEDIUM, not HIGH. No gate ran it:
the pytest gate (`bin/gates/checks.d/9270-pytest.sh`) runs `pytest` with the project's `testpaths`, which named only
`tests/core`.

## The fix

`pyproject.toml` names `tests/forge` in `testpaths`, so the pytest gate runs it on every push and in CI.

## Proof

```
uv run --quiet --frozen --project . pytest -q     # 86 passed, the severity test among them
```

## CHANGE LOG

- **2026-12-11** — forseti (the heart's PR loop), for pull request 1048. Source: the judge's verdict on head
  `a848a2f7f`.
- **2026-12-11** — forseti: the PR's new feature page and its two fix notes gained the CHANGE LOG RULES/06 asks of a
  new document (the rules-compliance ward refused the push without it).
