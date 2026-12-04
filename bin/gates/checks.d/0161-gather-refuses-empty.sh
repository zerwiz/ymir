#!/usr/bin/env bash
# gather-refuses-empty — the gather refuses a batch that changes nothing against the base.
#
# #995 — an errand already shipped by a squash is no ancestor of main, so the gather picked it and
# opened an empty PR. The gather now stops such a batch before the gates and before any push.
gate gather-refuses-empty "the gather refuses a batch that changes nothing against the base" \
     bash "$ROOT/bin/gates/tests/test_gather_refuses_empty.sh"
