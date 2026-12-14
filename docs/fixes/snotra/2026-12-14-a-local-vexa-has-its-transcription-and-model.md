# A local Vexa install has its transcription and its model

**What was wrong.** A fresh Vexa v0.12 install records meetings but writes no transcript, and agent
chat refuses to run, because neither transcription nor a model is configured. Its containers carry
no owner label.

**Fix.** `systems/snotra/services/vexa/vexa-local.sh` adds Vexa's own CPU transcription unit on the
stack's network, gives chat the local model rail, and labels the services and the spawned bot and
worker images. The model key is read from the vault by name.

**Online first.** With `--online`, chat uses the house's OpenCode Go route and falls back to the local
rail when the probe at render time fails. The provider refuses a request without
`x-opencode-session`, and Vexa's runtime forwards no custom header, so the labelled worker image
carries a small `claude` wrapper that sets one per conversation.

**Found on the way.** v0.12 dispatches the claude-code harness for chat whatever `VEXA_RUNNER` says,
so the rail is given through its Anthropic-compatible door. Upstream's transcription Dockerfile needs
BuildKit; the script writes a copy without the cache mount.

**Review.** The owner has no default, model ids are checked against the catalogue, values are
validated before they reach `.env` or YAML, the rail's port and key name come from the resolver,
the transcription image carries the labels under its own tag, and a failed step says where it stopped.

**Test.** `systems/snotra/tests/test_vexa_local.sh`, run by `bin/gates/checks.d/0564-vexa-local.sh`.

**Not fixed.** A bot in a Jitsi room captures mostly silent audio.
