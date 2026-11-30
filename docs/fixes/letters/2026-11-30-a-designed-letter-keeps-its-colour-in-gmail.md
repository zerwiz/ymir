# A designed letter keeps its colour in Gmail, and lists inside a card are lists

**Component:** letters · `systems/snotra/services/letters/letter-design.py`

## What was wrong

Two faults in the house letter design, found on a real draft:

- **The band lost its colour.** A theme may paint its header band with a CSS gradient. Gmail, Outlook and most webmail
  clients strip a gradient background completely. The band fell to white while the title stayed white, so the letter
  arrived with no colour and an invisible heading. Every theme with a gradient band was affected.
- **Lists printed raw dashes.** A block was rendered as a list only when every one of its lines was a list item. A
  card that opened with a sentence and then listed its points showed `- point` as plain text. Notes and callouts never
  rendered lists at all.

## What changed

- `mail_safe()` runs over every rendered letter. Each gradient background gets a solid colour underneath it:
  `bgcolor` on the tag and `background-color` in the style, using the gradient's last colour. The gradient stays as
  `background-image` for the clients that draw it.
- `render_inner()` groups a block's lines into runs of one kind (list, numbered rows, table, quote, text) and
  renders each run as what it is. Notes and callouts now use it too.

## Proof

- `letter-design.py --self-test` adds two checks. No theme renders a gradient without a solid colour under it, and a
  sentence followed by a list, in a card or a note, renders real list items.
- A real letter was rendered, its gradients stripped the way Gmail strips them, and checked in a browser: the band
  stays dark and the title readable, and every list has bullets.
- Two older failures remain in the self-test (the made-by line); they fail the same way without this change and are
  not touched here.

## CHANGE LOG

- 2026-11-30 — review-mend: added missing heading for #986
