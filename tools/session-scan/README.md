# session-scan — the session reader, vendored and pinned

Upstream: **`github.com/mpazik/session-scan`**, npm `session-scan@0.1.0`, **MIT**, no dependencies.

`session-scan-0.1.0.tgz` is the npm tarball, byte for byte. Its integrity, checked before every unpack
(`src/ymir_runtime/sessions/reader.py`):

```
sha512-SU+xyNrBBYrdWf12qMfYd8i7Sax8Zhnw+sQq4D5eaO4WWWp6eERN9zAl9676t4+wbw90anOZWQA4Ho52tNd8Og==
```

It reads Claude Code, Codex and pi JSONL into one event stream. It was read before adoption: it makes no
network call and writes nothing unless asked to. **Nothing in it is changed.** `read.mjs` is Ymir's driver:
it imports the library and keeps only the fields the scanner stores.

To move the pin: `npm pack session-scan@<version>`, read the new code, replace the tarball, and change the
version and integrity in `reader.py` and here.

It needs Node 22.18 or newer.

## CHANGE LOG

- **2026-12-10** — vendored at 0.1.0 for plan 368.
