"""The fleet session scanner (plan 368): `ymir sessions collect | ship | report | score | digest | serve`.

Every seat reads its own agent logs (the vendored `session-scan` reader), keeps one NDJSON file of
**executed** tool calls, and ships it to the heart's Postgres. julia scores the failures, a nightly
digest turns the worst classes into tickets and lessons, and a loopback API serves them.

Roots come from `ymir_runtime.paths` (env → recorded choice → one default). Nothing here names a
machine: the fleet registry does.
"""
