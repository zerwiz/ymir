#!/usr/bin/env bash
# gather-batch — the batch road merges, regenerates generated-register conflicts, and refuses an empty batch.
gate gather-batch "gather.sh gathers branches, regenerates generated conflicts and refuses an empty batch (plan 443)" \
     bash "$ROOT/.agents/tests/gather.test.sh"
