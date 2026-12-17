#!/usr/bin/env bash
# utgard-remote — the far door runs a labelled, ephemeral container on a build host over ssh; keeps it on failure, removes it on success.
gate utgard-remote "the far door runs only on a build host, labels and removes its container on success, and keeps it on failure" \
     bash "$ROOT/bin/forge/tests/test_utgard_remote.sh"
