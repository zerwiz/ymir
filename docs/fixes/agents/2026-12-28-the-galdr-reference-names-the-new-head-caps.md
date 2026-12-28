# The Galdr reference names the new Sága head caps

**2026-12-28 · component: agents · `.agents/skills/galdr-ymirsystem/assets/brokk-distro-runtime.md`**

## What was wrong

The Galdr runtime reference still described the old Sága head caps — a three-line well block and
`decision.sh head 5` — after PR #1322 lowered them to two lines and three decisions so a busy
head stays inside its 60-line / 8 KiB budget.

## What changed

The two passages now name the 2-line well cap and the 3-decision cap the session head asks for;
the daily decision digest still carries the top five.

## Proof

```
grep -n "at most two\|head 3" .agents/skills/galdr-ymirsystem/assets/brokk-distro-runtime.md
```
