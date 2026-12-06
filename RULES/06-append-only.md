# 06 — Documents show the latest; the change log keeps the history; data logs append

**What this is:** the law for how a record changes. **Status:** in force, rewritten 2026-12-06 at the Allfather's word.

**In three sentences.** A document people read always shows the current truth in its body: it is edited in place to
the latest text. Every change to it is recorded at the end, in its `## CHANGE LOG`: when, who, what changed, why, and
the source. Logs that are data (ledgers, event streams, trails, queues, append-only tables) are still appended to,
never rewritten.

## 1. Documents: the body is the latest

A document is anything a person reads: a rule, a contract, a skill, a plan, a README, a feature page, a guide, a note
under `$YMIR_HOME`.

- **Edit the body in place.** When a fact changes, change the sentence that states it. The body never carries an
  `Update <date>:`, `Appended <date>` or `Amendment` section that patches or contradicts the text above it.
- **No stale text in the body.** An old wording that is no longer true is removed from the body. It lives on in the
  change log entry that replaced it, and in git history.
- **Fold on the next touch.** A document that still carries appended dated sections from the older form has them
  folded into the body where they belong when it is next changed, and the change log says so.
- **A contradiction changes the rule first.** A change that contradicts a rule edits that rule in place, in the same
  change, with its change log line.

## 2. The change log: at the end, and append-only

Every document ends with a `## CHANGE LOG` section. It is the one part of a document that only grows.

Each entry is one dated line (or a short block) and names:

1. **When:** the date, `YYYY-MM-DD`.
2. **Who:** the person or the seat that made the change (and the worker, if one did it).
3. **What changed:** the section, and the old wording when it matters.
4. **Why:** the reason or the incident.
5. **Source:** the request (quoted if short), the PR, the plan or the fix note.

Example:

```markdown
## CHANGE LOG

- **2026-12-06** — <seat> (<machine>), for the operator. Rewrote section 2: the gate now runs before the push.
  Was: "after the push". Why: a broken push reached main. Source: the operator's request of 2026-12-06; PR #NNN.
```

- **An entry is never rewritten or deleted.** A wrong entry is corrected by a new entry that cites it.
- **The log is the last section.** Nothing comes after it.
- A document with no change log gains one on its next touch, with a first line saying its earlier history is its
  git log.

## 3. Data logs: append-only

Some records are data, not documents. They are the system's memory and are appended to, never rewritten, never
truncated, never reordered, and never lost in a move.

| Record | Why it appends |
|---|---|
| `$YMIR_HOME/hodd/memory/runes_audit.md` | the Runes ledger: each entry folds the previous checksum, so a rewritten line breaks every later one |
| `$YMIR_HOME/docs/append-only-log.md` | the decision log: what was decided, when and why |
| `docs/fixes/<component>/` | one file per fix; a correction is a new note citing the old |
| the well (`hodd/memory/`, RULES/20) | an episode is written once; a store is never rebuilt over |
| `*.jsonl`, branch outcomes, session logs, trails, the wake queue, append-only database tables | event streams; a re-run is a new file, not a shorter one |
| a document's `## CHANGE LOG` section | the history of that document |

- **Append, never rewrite.** A correction is a new entry that cites the old one.
- **Never truncate.** Rotation is a new file with a new name, never a shortened one.
- **Never rewrite shared history to tidy it.** A force-push or a history rewrite is weighed against this rule before
  it happens.

## 4. Never lose one in a move

A migration, re-clone, swap or backup **must carry every data log and the whole private set** (`$YMIR_HOME/**`). They
cannot be regenerated from code. Check by name before and after the move; a move that drops one is a violation, not
an accident.

```bash
for f in "$YMIR_HOME/docs/append-only-log.md" "$YMIR_HOME/hodd/memory/runes_audit.md"; do
  [ -e "$f" ] || echo "MISSING data log: $f"
done
ls "$YMIR_HOME/docs" "$YMIR_HOME/identity" "$YMIR_HOME/data" 2>/dev/null
[ -d docs/fixes ] || echo "MISSING docs/fixes"
```

This duty exists because a home swap once dropped the decision log, the masterplan, the plans and the private business
set: the backup carried `state`, `.env.local`, `data`, the realm and `workspace`, but not the home's `docs/` or
`assets/`. The code arrived; the memory did not. A backup is only as good as its file list.

## 5. Slimming a document

An always-loaded contract (`AGENTS.md`, a seat render, a machine's contract) may shed text that duplicates another
file only by **moving** it: the text goes intact into the file it duplicates, the contract names where it went, and
the move is checked by name (RULES/11, RULES/51).

**Related:** `RULES/04-hoard.md` (where private records live), `RULES/11-never-delete-only-move.md`,
`RULES/20-the-well-appends.md`, `RULES/52-documents-are-for-people.md`, `AGENTS.md`,
`.agents/skills/galdr-ymirsystem/assets/installation.md` (the move procedure).

## CHANGE LOG

- **2026-09-17** — the changelog was written through `CHANGELOG.d/` fragments, so branches stopped conflicting on one
  file.
- **2026-09-20** — `CHANGELOG.md` and its fragments retired; a change is recorded as one fix note per fix in
  `docs/fixes/<component>/`, read by `bin/gates/fixes.sh` and checked by `bin/gates/guards/fixes-guard.sh`. All 166
  entries were carried into notes.
- **2026-11-11** — a contract may be slimmed by moving text, never by losing it (RULES/51).
- **2026-11-12** — this document gained a CHANGE LOG section. Its earlier history is its git log.
- **2026-12-06** — the counsellor seat, at the Allfather's word. Rewrote the law. Was: every document, including the rules
  and everything under `$YMIR_HOME`, is append-only and corrected by new dated sections. Now: a document's body is
  edited in place to the latest text, and every change is recorded at the end in its CHANGE LOG (when, who, what,
  why, source). Data logs (ledgers, event streams, trails, queues, append-only tables) stay append-only. The
  2026-09-17, 2026-09-20 and 2026-11-11 amendments were folded into the body and this log. Why: appended dated
  sections hid the current truth. Source: the Allfather, 2026-12-06: "we must change all the append only rules so they make
  a changelog in the end instead but we need the documents updated with the latest text in the actual document."
