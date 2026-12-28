# The Galdr reference change carries its change log entry

**2026-12-28 · component: agents · `.agents/skills/galdr-ymirsystem/assets/brokk-distro-runtime.md`**

## What was wrong

The 2026-12-28 edit that aligned the Galdr runtime reference with the new Sága head caps
(`e11076518`, lines 131–133 and 152–155) changed the document body but left its `## CHANGE LOG`
(line 1423) without an entry. RULES/06 §2 requires every document change to record when, who,
what, why and the source.

## What changed

Added the 2026-12-28 entry to the document's `## CHANGE LOG`, naming the 2-line well cap and the
3-decision cap, the old wording, the reason and the source (PR #1322 and the fix note
`docs/fixes/agents/2026-12-28-the-galdr-reference-names-the-new-head-caps.md`).

## Proof

```
grep -n "2026-12-28" .agents/skills/galdr-ymirsystem/assets/brokk-distro-runtime.md
```
