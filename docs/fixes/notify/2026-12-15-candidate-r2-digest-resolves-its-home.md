# digest.py resolves its home through the house resolver

**2026-12-15 · component: notify · `bin/notify/digest.py`**

## What was wrong

When the Python resolver was out of reach, `digest.py` fell back to a guessed `~/Documents/ymirhome`. The whole-tree gate
`defaults-guard-seat-paths` refuses a guessed home, and it was red on the round 2 candidate.

## What changed

The fallback asks `bin/vault/hoard-lib.sh` for the home (`$YMIR_HOME` still wins). The collapse test also stopped
naming a literal home path. See the companion note on `house_quiet.py`.

## CHANGE LOG

- 2026-12-15 — Hœnir-worker (errand forseti-you-are-the-rules-59-can-bf6658e5), at the helm's word: first entry.
