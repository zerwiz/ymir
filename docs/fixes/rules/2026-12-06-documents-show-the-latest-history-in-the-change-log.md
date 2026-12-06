# Documents show the latest text; history goes in the CHANGE LOG; data logs stay append-only

**Date:** 2026-12-06 · **Component:** rules (`RULES/06-append-only.md`) · **Source:** the Allfather's word

## What was wrong

RULES/06 made every document append-only: the rules, the contract topics and everything under `$YMIR_HOME`. A
correction was a new dated section ("Appended …", "Amendment …", "Update …") below the text it corrected. Over time a
document's body held several versions of the same fact, and a reader had to find the last dated section to know the
current truth. The Allfather, 2026-12-06: *"we must change all the append only rules so they make a changelog in the
end instead but we need the documents updated with the latest text in the actual document."*

## What changed

- **RULES/06 rewritten.** A document's body is edited in place to the latest text, with no dated patch sections. Every
  change is recorded at the end in its `## CHANGE LOG`: when, who (person or seat), what changed (and the old
  wording when it matters), why, and the source. The change log only grows. Data logs (the Runes ledger, the
  decision log, fix notes, the well, event streams, trails, the wake queue, append-only tables) stay append-only,
  and the move duty is unchanged. Its own 2026-09-17, 2026-09-20 and 2026-11-11 amendments were folded in.
- **The contract:** `AGENTS.md` (*The first law*, Delivery item 2), `home-and-private-data.md`, `manual-and-rules.md`
  and `delivery.md` state the new law. The prior core is kept in `docs/contract-history/AGENTS-2026-12-06.md` for
  `bin/seat/contract-coverage.sh`.
- **Rules that cited the old law for documents:** RULES/08 (the document road's `RULES/*.md` row), 10 and 12 (their
  *Append-only* sections removed; 12's appended 2026-11-28 section folded into the body), 14 (FEATURES.md), 27, 52,
  and the RULES index line.
- **Skills and roles:** `ymir-host`, `elder-home` (and its ledger asset), the `elder` role, the collab kit's
  workbench skill, and every document template's CHANGE LOG comment (bragi-documents and the collab kit).

## What this does not change

- The document road in `branch-guard.sh` still lets a `RULES/*.md` change with zero deleted lines go straight to
  `main`; a rule edited in place goes by PR.
- `bin/records/note.sh` (the `ymir_note` door) still appends a dated section to a home document. It now runs against
  the new law and is owed a change: edit the named section in place and add a CHANGE LOG line.
- Other documents that still carry appended dated sections are folded when they are next touched (RULES/06 §1).

## CHANGE LOG

- **2026-12-06** — written with the change, by the counsellor seat at the Allfather's word.
