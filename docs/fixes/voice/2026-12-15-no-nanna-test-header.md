# The no-Nanna test no longer fails against its own index (P-0211)

**What was wrong.** `bin/voice/tests/test_no_nanna.sh` quoted the old name in its header; the generated
`bin/voice/INDEX.md` copies that header line, so the test found the old name in the index and failed.

**What changed.** The header no longer quotes it, and the index is regenerated. The test passes.
