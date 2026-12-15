#!/usr/bin/env bash
# hlidskjalf-compliance — the Reviews/Checks compliance read is cached, not re-run per poll (P-0169).
gate hlidskjalf-compliance "compliance is read once for five minutes and concurrent polls share one pass" \
     node --test "$ROOT/apps/hlidskjalf/server/compliance.test.ts"
