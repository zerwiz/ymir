#!/usr/bin/env bash
# gather-batch — the batch road merges, regenerates generated-register conflicts, and refuses an empty batch.
gather_batch_check() {
  bash "$ROOT/.agents/tests/gather.test.sh" &&
  bash "$ROOT/.agents/tests/batch-delivery.test.sh"
}
gate gather-batch "gather.sh gathers branches, regenerates generated conflicts and refuses an empty batch (plan 443)" gather_batch_check
